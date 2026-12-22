// Check the raw GPU grids against independent readings in the published
// grids, then check the climate the optical hierarchy actually sees.
import {earthGrid,earthGroup} from '../src/gpu/earth.ts';
import {computeProgram} from '../src/gpu/programs.ts';

// Longitude E, latitude N, signed metres, C, %, kg/m² and wind XYZ in m/s, total cloud %.
// Annual means on NCEP nodes. Relief averages the four surrounding pixels.
const readings = [
    [-60,-5,45,25.308,93.595,48.598,-0.854,-0.248,0.007,77.48],
    [15,25,547.6,22.909,27.378,13.367,-0.362,-0.736,3.077,15.911],
    [85,32.5,5111.4,-6.677,79.291,4.582,-3.709,1.13,-1.556,54.094],
    [150,-32.5,550.4,15.739,71.441,17.368,0.012,-0.089,0.06,34.882],
    [180,0,-5286.5,27.518,78.527,42.611,1.981,-0.748,-3.715,52.507],
    [0,0,-4790.4,25.953,84.031,44.571,-0.103,4.166,0.192,51.998],
    [0,90,-4204.5,-15.043,90.446,5.645,0.381,0,0.852,43.977],
    [0,-90,2860.7,-44.322,54.530,0.111,-3.74,0,-1.38,20.701]
];

export async function verifyEarth(gpu,probe,input,output,read,assert,console) {
    const {device} = gpu;
    const earth = await earthGrid(gpu);
    const survey = await computeProgram(gpu,'weather-world',{entry:'survey'});
    const group = earthGroup(gpu,survey,earth,null,null,null,null,null,earth.climate,input,output);
    const points = new Float32Array(readings.flatMap(([lon,lat])=>{
        // Stand at the landing meridian facing north. East is screen
        // right, the cross product of north with the outward vector.
        const a = lon*Math.PI/180-Math.atan2(4,-1), b = lat*Math.PI/180;
        const f = Math.cos(a)*Math.cos(b)/Math.sqrt(17);
        const right = Math.sin(a)*Math.cos(b)/Math.sqrt(17);
        return [f-4*right, Math.sin(b), -4*f-right, 0];
    }));
    device.queue.writeBuffer(input,0,points);
    const e = device.createCommandEncoder(), pass = e.beginComputePass();
    pass.setPipeline(survey);
    pass.setBindGroup(0,group);
    pass.dispatchWorkgroups(readings.length);
    pass.end();
    const bytes = readings.length*32;
    e.copyBufferToBuffer(output,0,read,0,bytes);
    device.queue.submit([e.finish()]);
    await read.mapAsync(GPUMapMode.READ);
    const raw = new Float32Array(read.getMappedRange(0,bytes).slice(0));
    read.unmap();
    const live = await probe(points);
    const tolerance = [6,0.04,0.07,0.04,0.01,0.01,0.01,0.07];
    const errors = tolerance.map((_,k)=>Math.max(...readings.map((site,i)=>Math.abs(raw[8*i+k]-site[2+k]))));
    let heat = 0, water = 0, datum = 0, liquid = 0;
    for(let i=0;i<readings.length;i++) {
        const [,,z,c,rh,pw,,,,cloud] = readings[i];
        const air = live.subarray(12*i,12*i+4);
        heat = Math.max(heat,Math.abs(air[2]-Math.max(0,(c+35)/70)));
        water = Math.max(water,Math.abs(air[0]+air[1]-(0.05+0.33*rh/100+0.12*pw/55+0.32*cloud/100)));
        liquid = Math.max(liquid,Math.abs(air[1]-0.4*(cloud/100)*(air[0]+air[1])));
        datum = Math.max(datum,Math.abs(air[3]-Math.max(0,z)));
    }
    console.log('Earth grid errors',{errors,heat,water,liquid,datum});
    assert.ok(errors.every((x,i)=>x<tolerance[i]),'Incorrect survey of registered Earth grids');
    // The VT root contains the 384-square resampling on each cube face.
    assert.ok(heat<0.01 && water<0.015 && liquid<0.01 && datum<100,'Earth seed missing from live weather');
    console.log('PASS Earth relief, normals, wind and live VT',readings.length);
}
