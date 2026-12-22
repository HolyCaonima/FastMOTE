// Compare the stored field with GLO-30 readings interpolated directly from
// the source GeoTIFF. Rows go south to north and columns west to east.
import {bind, computeProgram} from '../src/gpu/programs.ts';
import reference from './terrain-reference.csv?raw';

export async function verifyTerrain(gpu,renderer,scene,camera,pose) {
    const {device} = gpu;
    const pipeline = await computeProgram(gpu,'feet',{entry:'profile_ground'});
    const side = 81, count = side*side;
    const size = count*16;
    const {COPY_DST,COPY_SRC,STORAGE,MAP_READ} = GPUBufferUsage;
    const data = device.createBuffer({size,usage:COPY_SRC|COPY_DST|STORAGE});
    const read = device.createBuffer({size,usage:COPY_DST|MAP_READ});
    const group = bind(gpu,pipeline,renderer.uniform,scene.ground.nodes,scene.ground.field,data);
    renderer.fog.enabled = false;
    camera.fov = 1.1;
    renderer.soon = null;
    renderer.resize(960,540);
    const stats = scene.streaming;
    function settle() {
        for(let i=0;i<210;i++) {
            renderer.frame(camera.view(),null);
            vk('flush');
            if (i>=63 && !stats.pending) return;
        }
        throw Error('Terrain pages did not arrive '+JSON.stringify(stats));
    }
    const sample = async (origins,n) => {
        device.queue.writeBuffer(data,0,origins);
        const e = device.createCommandEncoder(), pass = e.beginComputePass();
        pass.setPipeline(pipeline);
        pass.setBindGroup(0,group);
        pass.dispatchWorkgroups(n);
        pass.end();
        e.copyBufferToBuffer(data,0,read,0,n*16);
        device.queue.submit([e.finish()]);
        await read.mapAsync(GPUMapMode.READ);
        const values = new Float32Array(read.getMappedRange(0,n*16).slice(0));
        read.unmap();
        return values;
    };
    // Cross a continent, while a previous change of direction is still
    // in flight. The one minute reading at this site would be 5453.75 m.
    pose(4200,-0.15);
    renderer.frame(camera.view(),null);
    vk('flush');
    const theta = Math.atan2(8,15)-87*Math.PI/180, phi = 28*Math.PI/180;
    const unit = [Math.cos(theta)*Math.cos(phi),Math.sin(phi),Math.sin(theta)*Math.cos(phi)];
    const point = unit.map(v=>v*(6371000+9600));
    camera.look(point,[0,0,0]);
    camera.pitch = -Math.PI/2;
    const replaced = stats.replaced;
    settle();
    const remote = await sample(new Float32Array([0,0,0,9600]),1);
    vk('log','Terrain remote '+JSON.stringify({height:remote[0],source:5368.75,...stats}));
    if (!(Math.abs(remote[0]-5368.75)<50 && remote[3]>0 && stats.replaced>replaced))
        throw Error('Missing remote 15 second relief');
    const loaded = stats.uploaded;
    pose(4200,-Math.PI/2);
    settle();
    const stationary = JSON.stringify(stats);
    for(let i=0;i<6;i++) { renderer.frame(camera.view(),null); vk('flush'); }
    vk('log','Terrain stream '+stationary);
    if (stats.failed || stats.pending || stats.uploaded<=loaded || JSON.stringify(stats)!==stationary)
        throw Error('Terrain cache failed to refill or stayed busy');
    vk('log','PASS disk terrain eviction, return and stillness');
    const eye = camera.view().eye;
    const angle = Math.atan2(4,1), latitude = Math.atan2(3,Math.sqrt(17)), radius = 6371000;
    const origins = new Float32Array(count*4);
    for (let i=0;i<count;i++) {
        const east = (i%side-40)*50;
        const north = (Math.floor(i/side)-40)*50;
        const a = angle+east/(radius*Math.cos(latitude)), b = latitude+north/radius;
        const r = radius+2400;
        origins.set([r*Math.cos(a)*Math.cos(b)-eye[0],r*Math.sin(b)-eye[1],-r*Math.sin(a)*Math.cos(b)-eye[2],2400],i*4);
    }
    const out = await sample(origins,count);
    const z = (x,y)=>out[4*(y*side+x)];
    let low = Infinity, high = -Infinity, sum = 0;
    for (let i=0;i<count;i++) {
        if (out[4*i+3]<0) throw Error('Missing terrain at survey point '+i);
        low = Math.min(low,out[4*i]);
        high = Math.max(high,out[4*i]);
        sum += out[4*i];
    }
    const profile = Array.from({length:17},(_,i)=>z(40,i*5));
    const heights = reference.trim().split(/[,\s]+/).map(Number);
    if (heights.length !== count) throw Error('Incomplete terrain reference');
    const errors = heights.map((h,i)=>Math.abs(out[4*i]-h)).sort((a,b)=>a-b);
    const mean = errors.reduce((a,b)=>a+b)/count;
    const p95 = errors[Math.floor(0.95*count)], worst = errors[count-1];
    // Compare the two arrays of east and north rises. A shifted or flipped
    // valley can retain the height range but cannot retain these gradients.
    let dot = 0, observed = 0, expected = 0;
    for (let i=0;i<count;i++) {
        for (const step of [1,side]) {
            if (step===1 ? i%side===side-1 : i+side>=count) continue;
            const a = out[4*(i+step)]-out[4*i], b = heights[i+step]-heights[i];
            dot += a*b;
            observed += a*a;
            expected += b*b;
        }
    }
    const slopeCosine = dot/Math.sqrt(observed*expected);
    vk('log','Terrain section '+JSON.stringify(profile));
    vk('log','Terrain survey '+JSON.stringify({count,low,high,average:sum/count,mean,p95,worst,slopeCosine,landing:z(40,40)}));
    if (!out.every(Number.isFinite) || !(Math.abs(sum/count-1598.95)<3 && Math.abs(high-low-263)<15 &&
        mean<2 && p95<5 && worst<20 && slopeCosine>0.95 && profile[7]<profile[8] && profile[13]-profile[7]>105))
        throw Error('The rendered field lost the measured valley or ridge');
    vk('log','PASS measured ground and valley section');
}
