// Offscreen probes use the same VkDevice, shaders and descriptors as the window.
import {ABOVE_CLOUD, CLOUD_VIEW} from '../src/world/flight.ts';
import {bind,computeProgram} from '../src/gpu/programs.ts';
import {verifyExchange} from './verify-exchange.js';
import {verifyTransport} from './verify-transport.js';
import {verifyPaths} from './verify-paths.js';
import {verifyEarth} from './verify-earth.js';
import {verifyPages} from './verify-pages.js';
import {verifyCloudLight} from './verify-cloud-light.js';
import {runProbe,verifyReceivers,verifyOptics,verifySky,verifyShell,verifyChords,verifySun,verifyPrefix} from './verify-optics.js';
import {PROFILES} from '../src/gpu/weather-passes.ts';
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
// The 48 m probe excludes both erosion bands. Look for a bank with
// neighbouring thick columns, taller cores and clear sky nearby.
// A projected image alone cannot distinguish layers of detached scraps.
async function verifyCloudBody(probe, targets, local, fog) {
    const size = 64, layers = 24;
    const points = new Float32Array(4*size*size*layers);
    const dz = fog.thickness/layers;
    // The frozen survey interleaves each direction with a second one
    // 16 km east. Only the first of each pair belongs to this grid.
    for (let i=0; i<size*size; i++) {
        const base = local[24*i+3]+fog.base;
        for (let k=0; k<layers; k++) {
            const j = 4*(layers*i+k);
            points.set(targets.subarray(8*i,8*i+3),j);
            points[j+3] = base+(k+0.5)*dz;
        }
    }
    const data = await probe(points);
    const thick = new Uint8Array(size*size);
    let clear=0, tall=0, core=0, best=0;
    for (let i=0; i<thick.length; i++) {
        let run=0, longest=0, tau=0;
        for (let k=0; k<layers; k++) {
            const sigma = data[12*(layers*i+k)+4];
            tau += sigma*dz;
            run = sigma>=0.003 ? run+1 : 0; // a quarter of peak extinction
            longest = Math.max(longest,run);
        }
        if (tau<0.01) clear++;
        if (longest*dz>=550) tall++;
        if (longest*dz>=300) { thick[i]=1; core++; }
    }
    // Nine columns on 130 m centres span just over a kilometre.
    for (let y=0; y<=size-9; y++) for (let x=0; x<=size-9; x++) {
        let occupied=0;
        for (let j=y; j<y+9; j++) for (let i=x; i<x+9; i++) occupied+=thick[j*size+i];
        best=Math.max(best,occupied);
    }
    console.log('Cloud body without erosion',{clear,core,tall,best});
    assert.ok(clear>256 && core>100 && tall>10 && best>30,'Missing coherent cloud body or clear gaps');
}

export async function verify(gpu,renderer,camera,up,ground,pose) {
    const {device}=gpu, fog=renderer.fog;
    renderer.resize(640,360);
    console.log('Weather bytes',fog.bytes);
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
    const { world, grain, repeat, directory } = fog.bindings;
    const group = bind(gpu, pipeline, renderer.uniform, grain, repeat, world, fog.passes.field, fog.passes.smoke.view, input, output, fog.bindings.near, null, null, null, null, directory);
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
            grid.push(...d, ground + CLOUD_VIEW);
        }
    }
    const targets = new Float32Array(grid);
    pose(12000000, -Math.PI/2);
    await draw(3);
    await verifyEarth(gpu,probe,input,output,read,assert,console);
    await verifyPaths(gpu,renderer,input,output,read,assert,console);
    const orbit = await probe(targets);
    pose(1.7, -0.08);
    await draw(72);
    const hear=renderer.onFeet;
    renderer.feet={at:up.map(x=>x*(6371000+ground+5)),down:up.map(x=>-x),course:[0,0,0],arc:0,rise:0};
    let foot;
    renderer.onFeet=(_,heights)=>{foot=ground+5+heights[12];};
    await draw(1);
    renderer.feet=null;
    renderer.onFeet=hear;
    const local = await probe(targets);
    assert.ok(Math.abs(foot-ground)<0.5, 'Landing point differs from foot survey '+foot);
    let error = 0, difference = 0, mass = 0;
    for (let i=0; i<local.length; i+=24) {
        assert.equal(local[i+4], orbit[i+4]);
        error += Math.abs(local[i+4] - local[i+5]);
        difference += Math.abs(local[i+4] - local[i+16]);
        mass += local[i+4];
    }
    assert.ok(mass > 0.1 && error/mass < 0.02 && difference/mass > 0.1);
    console.log('PASS 4096 frozen world samples at orbit and ground, local relative L1 error',error/mass,'16 km offset change',difference/mass);
    await verifyCloudBody(probe,targets,local,fog);
    const here = await probe(new Float32Array([...up, ground]));
    assert.ok(Math.abs(here[6] - ground) < 8);
    console.log('PASS ground cache vs landing survey', here[6], ground, foot);

    const seams = [];
    for (let axis=0; axis<3; axis++) for (const sign of [-1,1]) for (const side of [-1,1]) {
        for (const t of [-1,-0.99, -0.5, 0, 0.5, 0.99,1]) for (const delta of [-1e-6,1e-6]) {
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
        assert.ok(max < 0.005, 'Discontinuous climate on a cube edge '+max);
        console.log('PASS 12 cube seams, worst normalized difference', max);
    };
    await checkSeams();
    await verifyCloudLight(renderer,up,pose,capture,assert,console);
    pose(1.7,-0.08);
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
    const tree = fog.passes.tree;
    const spatial = await computeProgram(gpu, 'weather-probe', { entry: 'spatial' });
    const branches = bind(gpu, spatial, renderer.uniform, grain, repeat, world, fog.passes.field,
        fog.passes.smoke.view, null, output, null, null, tree.nodes, tree.atlas, linear, directory);
    async function checkFamilies() {
        const {nodes,layout,levels,side} = tree;
        const e = device.createCommandEncoder();
        e.copyBufferToBuffer(nodes,0,read,0,nodes.size);
        device.queue.submit([e.finish()]);
        await read.mapAsync(GPUMapMode.READ);
        const data = new Uint32Array(read.getMappedRange(0,nodes.size));
        const stride = layout.size/4;
        const offset = key => layout.fields[key].offset/4;
        const link=offset('child'), mask=offset('support'), range=offset('range_'), soot=offset('soot');
        const eye = camera.view().eye;
        let open=0, flat=0, empty=0, smokeCells=0, combined=0, phaseMin=1, phaseMax=-1;
        // Reconstruct the world keys in double precision, independently
        // of the GPU's signed shifts and the child's stored address.
        for (let l=0; l<levels; l++) {
            const edge = 4096 / 2**l;
            const start = eye.map(x => Math.floor(x/edge/(l?2:1))*(l?2:1) - 8);
            const low = eye.map(x => Math.floor(x/edge)-4);
            for (let i=0; i<side**3; i++) {
                const at = (l*side**3+i)*stride;
                const bits = data[at+mask];
                const interval = data[at+range];
                assert.ok(half(interval&65535)<=half(interval>>>16),'Reversed tree density range');
                if ((bits&7)===0) empty++;
                if (bits&(1<<30)) flat++;
                const particle = data[at+soot];
                if (particle&65535) {
                    smokeCells++;
                    if ((bits&7)===7) combined++;
                    const g=half(particle>>>16);
                    phaseMin=Math.min(g,phaseMin);
                    phaseMax=Math.max(g,phaseMax);
                }
                let base = 0xffffffff;
                if ((bits&7)!==0 && l+1<levels) {
                    const x=start[0]-low[0]+2*((i>>3)&7)+(i&1);
                    const y=start[1]-low[1]+2*((i>>6)&7)+((i>>1)&1);
                    const z=start[2]-low[2]+2*((i>>9)&7)+((i>>2)&1);
                    if (Math.min(x,y,z)>=0 && Math.max(x,y,z)<8) {
                        base=(l+1)*side**3+8*(x+8*y+64*z);
                        open++;
                    }
                }
                assert.equal(data[at+link]&65535,base&65535);
            }
        }
        read.unmap();
        console.log('Tree families',{open,flat,empty,smokeCells,combined,phaseMin,phaseMax});
        assert.ok(open>0 && flat>0 && empty>0 && combined>0 && phaseMax>phaseMin,'Missing tree states');
    }
    async function checkTree(name) {
        const n = 32768;
        const e = device.createCommandEncoder();
        const pass = e.beginComputePass();
        pass.setPipeline(spatial);
        pass.setBindGroup(0, branches);
        pass.dispatchWorkgroups(n/64);
        pass.end();
        e.copyBufferToBuffer(output,0,read,0,n*16);
        device.queue.submit([e.finish()]);
        await read.mapAsync(GPUMapMode.READ);
        const data = new Float32Array(read.getMappedRange(0,n*16));
        let misses=0, links=0, empty=0, waterError=0, smoky=0, wet=0;
        for (let i=0; i<data.length; i+=4) {
            if (data[i]&7) misses++;
            if (data[i]&24) links++;
            if (data[i+1]&4) smoky++;
            if (data[i+1]&3) wet++;
            if (data[i+2]===0) empty++;
            waterError+=data[i+3];
        }
        read.unmap();
        console.log('Tree',name,{n,misses,links,empty,wet,smoky,waterMAE:waterError/n,bytes:tree.bytes});
        assert.ok(!links && !misses && empty>0 && waterError/n<0.0002,'Invalid medium tree '+name);
        if (name==='mixed') assert.ok(smoky>0 && wet>0, 'Missing smoke or water probes');
    }
    async function sunlight(low = false) {
        const sun = await computeProgram(gpu, 'weather-probe', { entry: 'sunlight' });
        const group = bind(gpu, sun, renderer.uniform, grain, repeat, world, fog.passes.field,
            null, null, output, null, fog.bindings.optical, tree.nodes, tree.atlas, null, directory, tree.envelopes);
        const e = device.createCommandEncoder();
        const pass = e.beginComputePass();
        pass.setPipeline(sun);
        pass.setBindGroup(0, group);
        pass.dispatchWorkgroups(8,8,4);
        pass.end();
        const bytes = 64*64*4*16;
        e.copyBufferToBuffer(output,0,read,0,bytes);
        device.queue.submit([e.finish()]);
        await read.mapAsync(GPUMapMode.READ);
        const values = new Float32Array(read.getMappedRange(0,bytes));
        let n = 0, cached = 0, rendered = 0;
        for (let i=0; i<values.length; i+=4) {
            if (!values[i]) continue;
            n++;
            cached += Math.abs(values[i+1] - values[i+2]);
            rendered += Math.abs(values[i+1] - values[i+3]);
        }
        read.unmap();
        console.log(low ? 'Low sun' : 'Cloud sunlight','samples',n,'T MAE cache',cached/n,'rendered',rendered/n);
        await verifySun(gpu,renderer,output,read,assert,console,low);
        const target = profile === 'fast' ? 1.001 : low ? 0.8 : 0.75;
        assert.ok(n > 1000 && rendered <= cached * target && rendered/n < 0.25, 'Solar transmission regression');
    }
    async function transmission(name) {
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
        const bias = reference.reduce((sum,t,i)=>sum+resolved[i]-t,0)/reference.length;
        const errors = reference.map((t,i)=>Math.abs(t-resolved[i])).sort((a,b)=>a-b);
        read.unmap();
        const mae = errors.reduce((a,b)=>a+b)/errors.length;
        console.log(name,'local T MAE',mae,'P95',errors[Math.floor(errors.length*0.95)],'bias',bias);
        quality.push(mae);
    }
    for (const [name,h,pitch,offset] of [['above',ABOVE_CLOUD,-0.42,0],['inside',CLOUD_VIEW,-0.02,1],['mist',145,0,0],['ground',1.7,-0.08,0]]) {
        pose(h,pitch,0.16,offset);
        await draw(35);
        await transmission(name);
        await checkTree(name);
        if (name==='inside' || name==='ground') await verifyChords(gpu,renderer,output,read,assert,console,name);
        if (name === 'ground') await verifySky(gpu,renderer,output,read,assert,console);
        if (name === 'inside') {
            await sunlight();
            await verifySky(gpu,renderer,output,read,assert,console);
            const saved = renderer.look.sun;
            renderer.look.sun = up.map((x,k) => x*0.15 + east[k]*Math.sqrt(1-0.15**2));
            await draw(3);
            await sunlight(true);
            await verifySky(gpu,renderer,output,read,assert,console);
            renderer.look.sun = saved;
        }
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
    await verifyReceivers(gpu,renderer,output,read,assert,console);
    // The darkest ray need not hit a kernel. Check every column on the
    // six-metre plane for monotonicity, change and frozen repeatability.
    const [w,h] = PROFILES[profile].near;
    const sample = async () => probe(pixels.subarray(0,4*w*h));
    const beforePuffs = await sample();
    fog.puffs = [
        {centre: [0,0.6,0], radius: 0.01, rate: 25},
        {centre: [0.05,0.6,0], radius: 0.2, rate: 1.5},
        {centre: [0.1,0.45,0], radius: 0.24, rate: 2.0},
        {centre: [-0.4,0.45,0], radius: 0.075, rate: 1.2},
    ];
    await draw(1);
    const kernels=await computeProgram(gpu,'weather-integral-test',{entry:'kernels'});
    const kernelGroup=bind(gpu,kernels,renderer.uniform,null,null,null,null,null,null,output);
    const data=await runProbe(device,kernels,kernelGroup,output,read,1024*16,16);
    let covered=0, depthError=0, momentError=0;
    for(let i=0;i<data.length;i+=4) {
        if(data[i]>0.1) covered++;
        depthError=Math.max(depthError,Math.abs(data[i]-data[i+2]));
        momentError=Math.max(momentError,Math.abs(data[i+1]-data[i+3]));
    }
    console.log('Compact kernels',{covered,depthError,momentError});
    assert.ok(covered>200 && depthError<0.00001 && momentError<0.00001,'Compact primitive error');
    await verifyReceivers(gpu,renderer,output,read,assert,console);
    const puffImage=await sample();
    await draw(2);
    const frozen=await sample();
    let darkened=0, increase=0;
    for (let i=8;i<puffImage.length;i+=12) {
        assert.equal(frozen[i],puffImage[i]);
        const change=beforePuffs[i]-puffImage[i];
        if (change>0.005) darkened++;
        increase=Math.max(increase,-change);
    }
    console.log('Frozen kernel columns',{darkened,increase});
    assert.ok(darkened>50 && increase<=0.0005,'Bad compact extinction');
    fog.puffs=[];
    await draw(1);
    assert.deepEqual(await metrics(), active);
    // Slice 11 ends at six metres. Freeze every medium, then compare the
    // combined optical path with the product of three independent draws.
    const smoke = await sample();
    for (let i=8;i<smoke.length;i+=12) assert.equal(smoke[i],beforePuffs[i]);
    const strength = fog.plume;
    fog.plume = 0;
    fog.cloud = 1;
    fog.setBase(-0.18*fog.thickness);
    await draw(3);
    const cloud = await sample();
    fog.cloud = 0;
    // At the dry end of the mist model, six metres at unit density
    // give only 0.000936 optical depth. Make all three signals resolvable.
    fog.density = 3;
    await draw(3);
    const mist = await sample();
    fog.plume = strength;
    fog.cloud = 1;
    await draw(3);
    const mixed = await sample();
    await checkTree('mixed');
    await checkFamilies();
    await verifyOptics(gpu,renderer,output,read,assert,console);
    await verifyTransport(gpu,renderer,camera,output,read,assert,console);
    await verifyExchange(gpu,renderer,output,read,assert,console);
    let overlap = 0, worst = 0;
    for (let i=8;i<mixed.length;i+=12) {
        if (Math.max(smoke[i],cloud[i],mist[i]) < 0.999) overlap++;
        worst = Math.max(worst, Math.abs(mixed[i] - smoke[i]*cloud[i]*mist[i]));
    }
    console.log('Six metre samples below 0.999', [smoke,cloud,mist].map(x=>x.filter((v,i)=>i%12===8 && v<0.999).length));
    console.log('Three media at six metres, overlapping rays',overlap,'worst T difference',worst);
    assert.ok(overlap > 100 && worst < 0.002, 'Incorrect mixed extinction');
    assert.deepEqual(gpu.errors, []);
    assert.ok(quality.every(mae=>mae < 0.02), 'Excessive local transmission error');


    // Cross the radial join with a constant projected footprint at the
    // cloud centre. Read T before tone mapping, through the real shade pass.
    fog.plume = fog.density = 0;
    fog.setBase(620);
    fog.cloud = 1;
    fog.coverage = 0.44;
    async function capture(mode, frames) {
        fog.debug = mode;
        await draw(frames);
        const e = device.createCommandEncoder();
        e.copyTextureToBuffer({ texture:renderer.picture }, { buffer:read,bytesPerRow:640*8 }, [640,360]);
        device.queue.submit([e.finish()]);
        await read.mapAsync(GPUMapMode.READ);
        const data = new Uint16Array(read.getMappedRange(0,640*360*8));
        const green = new Float32Array(640*360);
        for (let i=0;i<green.length;i++) green[i] = half(data[4*i+1]);
        read.unmap();
        return green;
    }
    const means = [], radiance = [];
    for (const h of [28800,29900,30200,30400,30600,30800,31000,31500,32600,38000,40000]) {
        pose(h,-Math.PI/2,0.16,1);
        camera.fov = 2*Math.atan(950/(h-CLOUD_VIEW));
        for (const mode of [1,2]) {
            const data = await capture(mode,mode === 1 ? 6 : 2);
            if (mode === 2 && h === 38000) await verifySky(gpu,renderer,output,read,assert,console);
            (mode === 1 ? means : radiance).push(data.reduce((sum,x)=>sum+x,0)/data.length);
        }
    }
    const source = radiance.map((x,i)=>x/(1-means[i]));
    console.log('Cloud source across radial join',source.map(x=>x.toFixed(4)).join(' '));
    const jump = Math.max(...source.slice(1).map((x,i)=>Math.abs(x/source[i]-1)));
    console.log('Maximum relative change in cloud source', jump);
    assert.ok(jump < 0.006, 'Abrupt change in cloud lighting across the radial join');
    console.log('Cloud T across radial join',means.map(x=>x.toFixed(4)).join(' '));
    assert.ok(Math.max(...means) < 0.98 && Math.max(...means)-Math.min(...means) < 0.005, 'Radial join changes cloud coverage');
    // A frozen view bypasses temporal sampling. Follow the real wind and
    // camera instead, checking both the steady flight and the first frame
    // after a cut against the instantaneous two-metre reference.
    camera.fov = Math.PI/3;
    fog.debug = 0;
    fog.paused = false;
    fog.density = 0.86;
    for (let i=0;i<24;i++) {
        pose(145,0.36,0.16+i*0.0004,i*0.00025);
        fog.step(1/60);
        await draw(1);
        if (i===15 || i===23) await transmission('moving '+i);
    }
    pose(CLOUD_VIEW,-0.02,0.16,1);
    await draw(1);
    assert.ok(fog.cut, 'Expected a camera cut');
    await transmission('cut');
    await checkTree('cut');
    assert.ok(quality.every(mae=>mae < 0.02), 'Excessive transmission error in motion');
    // Compare the same one-metre world cells across a moving window with
    // the wind frozen. Re-key them from absolute coordinates on the CPU.
    async function frozenCloud() {
        const {nodes,layout,side}=tree;
        const size=side**3*layout.size;
        const e=device.createCommandEncoder();
        e.copyBufferToBuffer(nodes,12*size,read,0,size);
        device.queue.submit([e.finish()]);
        await read.mapAsync(GPUMapMode.READ);
        const data=new Uint32Array(read.getMappedRange(0,size));
        const origin=camera.view().eye.map(x=>2*Math.floor(x/2)-side/2);
        const result=new Map();
        for (let i=0; i<side**3; i++) {
            const x=origin[0]+2*((i>>3)&7)+(i&1);
            const y=origin[1]+2*((i>>6)&7)+((i>>1)&1);
            const z=origin[2]+2*((i>>9)&7)+((i>>2)&1);
            const field=(i*layout.size+layout.fields.water.offset)/4;
            result.set([x,y,z].join('/'),half(data[field]&65535));
        }
        read.unmap();
        return result;
    }
    fog.paused=true;
    await draw(2);
    const original=await frozenCloud();
    pose(CLOUD_VIEW,-0.02,0.18,1.002);
    await draw(2);
    let common=0, change=0, total=0;
    for (const [key,value] of await frozenCloud()) {
        if (!original.has(key)) continue;
        change+=Math.abs(value-original.get(key));
        total+=original.get(key);
        common++;
    }
    console.log('Tree world cells',common,'relative L1',change/total);
    assert.ok(common>1000 && common<original.size && total>0.01 && change/total<0.01,'Tree is not anchored');
    await verifyPages(gpu,renderer,pose,draw,output,read,assert,console);
    fog.density=0;
    for (const h of [38000,110000,600000,2400000,8000000,11600000,36000000,384400000,1000000000]) {
        pose(h,-Math.PI/2,0.16,1);
        camera.fov=h===38000 ? 2*Math.atan(950/(h-CLOUD_VIEW)) : 0.92*Math.min(1,14371000/(h+6371000));
        const image=await capture(1,5);
        await verifyShell(gpu,renderer,output,read,assert,console,image,h);
        if (h>40000) await verifyPrefix(gpu,renderer,output,read,assert,console,h);
    }
    camera.fov=1.1;
    for (const [h,pitch] of [[145,-0.08],[8000,-0.68],[30200,-0.32],[38000,-Math.PI/2]]) {
        pose(h,pitch,0.16,1);
        await draw(2);
        await verifyPrefix(gpu,renderer,output,read,assert,console,h,true);
    }
    camera.fov=0.92;
    // Eclipse edge and the strongest forward peak, just outside the atmosphere.
    const savedSun=renderer.look.sun;
    pose(110000,-0.35,0.16,1);
    renderer.look.sun=up.map((x,k)=>-0.18*x+Math.sqrt(1-0.18**2)*east[k]);
    await draw(3);
    await verifyPrefix(gpu,renderer,output,read,assert,console,'dusk');
    renderer.look.sun=savedSun;
    assert.deepEqual(gpu.errors, []);
}
