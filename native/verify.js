// Offscreen probes use the same VkDevice, shaders and descriptors as the window.
import {bind,computeProgram} from '../src/gpu/programs.ts';
const assert = {
    ok(condition, message='Verification failed') { if(!condition) throw Error(message); },
    equal(a,b) { if(a!==b) throw Error(a+' != '+b); },
    deepEqual(a,b) { assert.equal(JSON.stringify(a),JSON.stringify(b)); }
};
const console = {log: (...args)=>vk('log', args.map(x=>typeof x==='object'?JSON.stringify(x):x).join(' '))};
function half(word) {
    const exp=(word>>10)&31, mantissa=word&1023;
    if (exp===31) throw Error("Non-finite HDR sample");
    return (word>>15?-1:1)*(exp===0 ? mantissa*2**-24 : (1+mantissa/1024)*2**(exp-15));
}
export async function verify(gpu,renderer,camera,up,ground,pose) {
    const {device}=gpu, fog=renderer.fog;
    renderer.resize(640,360);
    const draw = async count => {
        for(let i=0;i<count;i++) {
            renderer.frame(camera.view(),null);
            vk('flush');
        }
    };
    // Compare identical rays. Subpixel offsets from display AA move the rays.
    renderer.look.upscale = false;
    const pipeline = await computeProgram(gpu, 'weather-probe');
    const count = ({fast:48,balanced:64,ultra:96}[profile])**3;
    const capacity = count*16;
    const buffer = (size, usage) => device.createBuffer({ size, usage });
    const input = buffer(capacity, GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST);
    const output = buffer(3*capacity, GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC);
    const read = buffer(3*capacity, GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ);
    const { world, grain, repeat } = fog.bindings;
    const group = bind(gpu, pipeline, renderer.uniform, grain, repeat, world, fog.passes.field, fog.passes.smoke.view, input, output, fog.bindings.near);
    async function probe(points) {
        const n = points.length / 4;
        device.queue.writeBuffer(input, 0, points);
        const e = device.createCommandEncoder();
        const pass = e.beginComputePass();
        pass.setPipeline(pipeline);
        pass.setBindGroup(0, group);
        pass.dispatchWorkgroups(Math.ceil(n/64));
        pass.end();
        e.copyBufferToBuffer(output, 0, read, 0, n*48);
        device.queue.submit([e.finish()]);
        await read.mapAsync(GPUMapMode.READ);
        const data = new Float32Array(read.getMappedRange(0, n*48).slice(0));
        read.unmap();
        assert.ok(data.every(Number.isFinite));
        return data;
    }
    const grid = [];
    const east = fog.direction;
    const north = [east[1]*up[2]-east[2]*up[1],east[2]*up[0]-east[0]*up[2],east[0]*up[1]-east[1]*up[0]];
    for (let j=0; j<64; j++) for (let i=0; i<64; i++) {
        for (const repeat of [0, 16384]) {
            const d = up.map((x,k) => x + ((i*130-4160+repeat)*east[k] + (j*130-4160)*north[k])/6371000);
            grid.push(...d, ground + 1950);
        }
    }
    const targets = new Float32Array(grid);
    pose(12000000, -Math.PI/2);
    await draw(3);
    const orbit = await probe(targets);
    pose(1.7, -0.08);
    await draw(72);
    const local = await probe(targets);
    let error = 0, difference = 0, mass = 0;
    for (let i=0; i<local.length; i+=24) {
        assert.equal(local[i+4], orbit[i+4]);
        error += Math.abs(local[i+4] - local[i+5]);
        difference += Math.abs(local[i+4] - local[i+16]);
        mass += local[i+4];
    }
    assert.ok(mass > 0.1 && error/mass < 0.02 && difference/mass > 0.1);
    console.log('PASS 4096 frozen world samples at orbit and ground, local relative L1 error',error/mass,'16 km offset change',difference/mass);
    const here = await probe(new Float32Array([...up, ground]));
    assert.ok(Math.abs(here[6] - ground) < 8);
    console.log('PASS ground cache vs landing survey', here[6], ground);

    const seams = [];
    for (let axis=0; axis<3; axis++) for (const sign of [-1,1]) for (const side of [-1,1]) {
        for (const t of [-0.99, -0.5, 0, 0.5, 0.99]) for (const delta of [-1e-6,1e-6]) {
            const p = [t,t,t];
            p[axis] = sign*(1+delta);
            p[(axis+1)%3] = side;
            seams.push(...p, 3000);
        }
    }
    const checkSeams = async () => {
        const edges = await probe(new Float32Array(seams));
        let max = 0;
        for (let i=0; i<edges.length; i+=24) for (let k=0; k<4; k++) {
            max = Math.max(max, Math.abs(edges[i+k]-edges[i+12+k]) / (k===3 ? 2300 : 1));
        }
        assert.ok(max < 0.005, 'Discontinuous climate on a cube edge');
        console.log('PASS 12 cube seams, worst normalized difference', max);
    };
    await checkSeams();
    for (let i=0; i<12; i++) { fog.step(0.25); await draw(1); }
    await checkSeams();
    const evolved = await probe(targets);
    assert.ok(evolved.some((v,i) => i%12<3 && v!==local[i]));
    console.log('PASS climate evolves');
    const reconstruction = await computeProgram(gpu,'weather-resolved');
    const linear = device.createSampler({ minFilter:'linear', magFilter:'linear' });
    const { near, far, shafts } = fog.bindings;
    fog.paused = true;
    const quality = [];
    for (const [name,h,pitch,offset] of [['above',3250,-0.42,0],['inside',1900,-0.02,1],['mist',145,0,0],['ground',1.7,-0.08,0]]) {
        pose(h,pitch,0.16,offset);
        await draw(35);
        const reference = await fog.reference(2, renderer.uniform, renderer.hullDepth, renderer.seen);
        const g = bind(gpu, reconstruction, renderer.uniform, renderer.hullDepth.createView(), near, far[fog.index], shafts, linear, output, renderer.seen);
        const e = device.createCommandEncoder();
        const pass = e.beginComputePass();
        pass.setPipeline(reconstruction);
        pass.setBindGroup(0,g);
        pass.dispatchWorkgroups(16,9);
        pass.end();
        e.copyBufferToBuffer(output,0,read,0,reference.length*4);
        device.queue.submit([e.finish()]);
        await read.mapAsync(GPUMapMode.READ);
        const resolved = new Float32Array(read.getMappedRange(0,reference.length*4));
        const errors = reference.map((t,i)=>Math.abs(t-resolved[i])).sort((a,b)=>a-b);
        read.unmap();
        const mae = errors.reduce((a,b)=>a+b)/errors.length;
        console.log(name,'local T MAE',mae,'P95',errors[Math.floor(errors.length*0.95)]);
        quality.push(mae);
    }
    const pixels = new Float32Array(4*count);
    for (let i=0; i<pixels.length; i+=4) pixels.set([...up,ground], i);
    async function metrics() {
        const data = await probe(pixels);
        let mass = 0, t = 1;
        for (let i=0; i<data.length; i+=12) {
            t = Math.min(t,data[i+8]);
            mass += data[i+11];
        }
        return { t, mass };
    }
    fog.paused = true;
    fog.density = 0;
    fog.coverage = 1;
    fog.setBase(-0.18*fog.thickness);
    await draw(3);
    const settled = await metrics();
    assert.ok(settled.t < 0.999, 'Cloud did not reach eye level');
    fog.setBase(620);
    await draw(3);
    assert.equal((await metrics()).t, 1);
    console.log('PASS cloud reaches the first 6 m at eye level, lifting clears them');
    fog.cloud = 0;
    fog.paused = false;
    fog.ignite(camera.view());
    for (let i=0; i<64; i++) { fog.step(1/30); await draw(1); }
    const active = await metrics();
    assert.ok(active.mass > 1 && active.t < 0.95);
    fog.paused = true;
    fog.step(1);
    await draw(4);
    assert.deepEqual(await metrics(), active);
    pose(500, 0);
    await draw(2);
    pose(1.7,-0.08);
    await draw(2);
    assert.deepEqual(await metrics(), active);
    console.log('PASS smoke-only extinction, freeze and return', active);
    assert.deepEqual(gpu.errors, []);
    assert.ok(quality.every(mae=>mae < 0.02), 'Excessive local transmission error');

    // Cross the radial join with a constant projected footprint at the
    // cloud centre. Read T before tone mapping, through the real shade pass.
    fog.plume = fog.density = 0;
    fog.cloud = 1;
    fog.coverage = 0.44;
    const means = [], radiance = [];
    for (const h of [28800,29900,30200,30400,30600,30800,31000,31500,32600,38000,40000]) {
        pose(h,-Math.PI/2,0.16,1);
        camera.fov = 2*Math.atan(950/(h-1900));
        for (const mode of [1,2]) {
            fog.debug = mode;
            await draw(mode === 1 ? 6 : 2);
            const e = device.createCommandEncoder();
            e.copyTextureToBuffer({ texture:renderer.picture }, { buffer:read,bytesPerRow:640*8 }, [640,360]);
            device.queue.submit([e.finish()]);
            await read.mapAsync(GPUMapMode.READ);
            const data = new Uint16Array(read.getMappedRange(0,640*360*8));
            let sum = 0;
            // Green channel of the linear HDR integral or scalar T.
            for (let i=1;i<data.length;i+=4) sum+=half(data[i]);
            (mode === 1 ? means : radiance).push(sum/(640*360));
            read.unmap();
        }
    }
    const source = radiance.map((x,i)=>x/(1-means[i]));
    console.log('Cloud source across radial join',source.map(x=>x.toFixed(4)).join(' '));
    const jump = Math.max(...source.slice(1).map((x,i)=>Math.abs(x/source[i]-1)));
    console.log('Maximum relative change in cloud source', jump);
    assert.ok(jump < 0.1, 'Abrupt change in cloud lighting across the radial join');
    console.log('Cloud T across radial join',means.map(x=>x.toFixed(4)).join(' '));
    assert.ok(Math.max(...means) < 0.98 && Math.max(...means)-Math.min(...means) < 0.05, 'Radial join changes cloud coverage');
    assert.deepEqual(gpu.errors, []);
}
