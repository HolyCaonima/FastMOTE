/** Exercise the same Vulkan application used for play, with native validation enabled. */
import { readFileSync, mkdirSync } from 'node:fs';
import { LANDING_HEIGHT } from '../src/world/flight.ts';
import { spawnSync } from 'node:child_process';
import { resolve } from 'node:path';
import assert from 'node:assert/strict';

mkdirSync('scratch',{recursive:true});
const app = resolve(process.env.FASTMOTE_EXE ?? 'FastMOTE.exe');
function check(mode, profile) {
    console.log(profile, mode);
    const result = spawnSync(app,[mode,'--validation','--'+profile],{cwd:'scratch', windowsHide:true});
    if (result.error) throw result.error;
    const log = readFileSync('scratch/native-check.log','utf8');
    if (mode!=='--check-input' || result.status!==0) console.log(log);
    assert.equal(result.status,0);
    assert.match(log,/Validation errors: 0/);
    if (mode==='--check-input') {
        const frames = [...log.matchAll(/^Input (\d+) ([\d.]+) m/gm)];
        assert.equal(frames.length,120,'Incomplete input replay');
        const height = frames.map(([,i,h],index)=>{
            assert.equal(+i,index);
            return +h-LANDING_HEIGHT;
        });
        // F5 into a cold cache, turn while the coarse parents are on
        // screen, then hold C long enough to fly through the floor.
        assert.ok(height.slice(0,60).every(h=>Math.abs(h-1.7)<0.06),'Cold F5 displaced the camera');
        assert.ok(height[75]<1.1,'C did not move the camera');
        assert.ok(Math.min(...height)>-0.5 && height.at(-1)<0.8,'Ground contact failed');
        console.log('PASS same-frame key, drag, wheel, cold F5 and descent to contact');
    }
    if (mode === '--verify') {
        assert.match(log,/PASS Earth relief, normals, wind and live VT/);
        assert.match(log,/PASS measured ground and valley section/);
        assert.match(log,/PASS disk terrain eviction, return and stillness/);
        assert.match(log,/PASS smoke-only/);
        assert.match(log,/Compact kernels/);
        assert.match(log,/World connections/);
        assert.equal((log.match(/Mixed reference/g) ?? []).length,2);
        assert.match(log,/Oblique air/);
        assert.match(log,/Oblique water/);
        assert.match(log,/Transport boundaries/);
        assert.match(log,/Incident field/);
        assert.match(log,/Angular orders/);
        assert.match(log,/Query costs/);
        assert.match(log,/Frozen kernel columns/);
        assert.equal((log.match(/Regional candidates/g) ?? []).length,2);
        assert.equal((log.match(/Plume receiver/g) ?? []).length,6);
        assert.match(log,/Three media at six metres/);
        assert.match(log,/Tree mixed/);
        assert.match(log,/PASS VT residency/);
        assert.match(log,/PASS optical field integrals/);
        assert.match(log,/Bank profiles/);
        assert.match(log,/Cloud body without erosion/);
        assert.equal((log.match(/Cloud light continuity/g) ?? []).length,2);
        assert.match(log,/Optical section/);
        assert.equal((log.match(/Camera intervals/g) ?? []).length,2);
        assert.equal((log.match(/Orbital T /g) ?? []).length,9);
        assert.match(log,/Fitted columns/);
        assert.match(log,/Optical supports/);
        assert.match(log,/Optical path consistency/);
        assert.equal((log.match(/Radial air /g) ?? []).length,9);
        assert.equal((log.match(/Local air /g) ?? []).length,4);
        assert.equal((log.match(/Remote sunlight /g) ?? []).length,6);
        assert.equal((log.match(/Sky directions/g) ?? []).length,4);
        assert.match(log,/Low sun samples/);
        assert.match(log,/cut local T MAE/);
    }
}
const profiles = process.argv.includes('--all') ? ['fast','balanced','ultra'] : ['balanced'];
for (const profile of profiles) check('--verify', profile);
check('--check-input', 'balanced');
check('--check', 'balanced');
// At each F7 stop the z = -6,291,456 m brick face cuts an ellipse in
// front of the western Pacific. Measure contrast in the real picture
// on the spherical intersection, relative to a band on either side.
const distant = new Map([[251,36000000],[263,384400000],[275,1e9]]);
function ringContrast(pixels,height) {
    const radius=6371000, eye=radius+height+LANDING_HEIGHT;
    const focal=270/Math.tan(0.46*14371000/(radius+height));
    const zUp=-4/Math.sqrt(26), zEast=-1/Math.sqrt(17), zNorth=12/Math.sqrt(26*17);
    const count=[0,0,0], green=[0,0,0];
    for(let y=0;y<540;y++) for(let x=0;x<960;x++) {
        const u=(x+0.5-480)/focal, v=(270-y-0.5)/focal;
        const k=1+u*u+v*v;
        const disc=eye*eye-k*(eye*eye-radius*radius);
        if(disc<0) continue;
        const t=(eye-Math.sqrt(disc))/k;
        const dz=(eye-t)*zUp+t*(u*zEast+v*zNorth)+6291456;
        const band=Math.round(dz/12000)+1;
        if(band<0 || band>2) continue;
        green[band]+=pixels[4*(960*y+x)+1];
        count[band]++;
    }
    assert.ok(count.every(n=>n>300),'Missing the orbital ring sample');
    const [a,b,c]=green.map((value,i)=>value/count[i]);
    return Math.abs(b-(a+c)*0.5);
}
// Look away from the seam too. In this fixed view, a splat cutting
// through the clouds leaves a dark spot with four much brighter sides.
function darkSpots(pixels) {
    let spots=0;
    for(let y=2;y<538;y++) for(let x=2;x<958;x++) {
        const i=(y*960+x)*4+1;
        const adjacent=Math.min(pixels[i-8],pixels[i+8],pixels[i-7680],pixels[i+7680]);
        if(adjacent-pixels[i]>32) spots++;
    }
    return spots;
}
const images = [44,53,56,59,84,104,159,229,232,239,251,263,275,287].map(i=>{
    const pixels=readFileSync('scratch/vk-'+i+'.bmp');
    assert.equal(pixels.readInt32LE(18),960);
    assert.equal(pixels.readInt32LE(22),-540);
    const data=pixels.subarray(pixels.readUInt32LE(10));
    assert.equal(data.length,960*540*4);
    let max=0,min=255;
    for(let p=1;p<data.length;p+=4){max=Math.max(max,data[p]); min=Math.min(min,data[p]);}
    assert.ok(max-min>10,'Flat output in frame '+i);
    if(distant.has(i)) {
        const height=distant.get(i);
        const contrast=ringContrast(data,height), spots=darkSpots(data);
        console.log('Orbital terrain',{height,contrast,spots});
        assert.ok(contrast<6,'Terrain brick cuts a ring in the cloud bank');
        assert.ok(spots<30,'Terrain splats pierce the cloud bank');
    }
    return data;
});
for(let i=1;i<images.length;i++) assert.ok(!images[i].equals(images[i-1]),'Frozen swapchain');
const puff = readFileSync('scratch/vk-219.bmp');
const plume = puff.subarray(puff.readUInt32LE(10));
assert.ok(plume.length===images[7].length && !plume.equals(images[7]),'Missing moving puffs');
// The two F6 sections each have a straight one-pixel border, even when
// there is no smoke. Check the actual swapchain after the menu action.
for (const index of [2,8]) for (const y of [16,225]) {
    const row=images[index].subarray((960*y+541)*4,(960*y+944)*4);
    const green=Array.from(row).filter((_,i)=>i%4===1);
    assert.ok(Math.max(...green)-Math.min(...green)<=2,'Missing medium tree section');
}
console.log('PASS 14 distinct Vulkan swapchain captures plus a moving puff capture, including virtual pages, the medium tree and all distant views');
