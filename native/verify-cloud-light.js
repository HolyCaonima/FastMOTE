// Look for a band across the cloud tops, without consulting the light
// map's extent or its projection. A single crest can have high contrast.
// A coherent step across most of the screen is the failure of interest.
import {Day} from '../src/world/day.ts';

function bandContrast(T, green) {
    const peaks = [];
    for (let start=0; start<640; start+=64) {
        let peak=0, rows=0;
        for (let y=96; y<=170; y+=2) {
            const jumps=[];
            for (let x=start; x<start+64; x+=2) {
                const a=(y-6)*640+x, b=(y+6)*640+x;
                // Only compare opaque columns. A real opening through the
                // cloud changes the transmission as well as its radiance.
                if (T[a]>0.02 || T[b]>0.02) continue;
                const u=green[a], v=green[b];
                jumps.push((u-v)/Math.max(1e-5,u+v));
            }
            if (jumps.length<16) continue;
            jumps.sort((a,b)=>a-b);
            peak=Math.max(peak,Math.abs(jumps[jumps.length>>1]));
            rows++;
        }
        if (rows>=12) peaks.push(peak);
    }
    peaks.sort((a,b)=>a-b);
    return {strips:peaks.length, contrast:peaks[peaks.length>>1]};
}

export async function verifyCloudLight(renderer,up,pose,capture,assert,console) {
    const {fog,look}=renderer;
    const {coverage,paused,debug}=fog;
    const sun=look.sun;
    fog.paused=true;
    fog.coverage=0.85;
    look.sun=new Day(up,16.27).sun;
    for (const turn of [3.3,2.4]) {
        pose(3220,-0.355,turn,0);
        const T=await capture(1,4);
        const green=await capture(2,2);
        const {strips,contrast}=bandContrast(T,green);
        console.log('Cloud light continuity',{turn,strips,contrast});
        assert.ok(strips>=8 && contrast<0.16,'Lighting seam across the cloud bank');
    }
    look.sun=sun;
    Object.assign(fog,{coverage,paused,debug});
}
