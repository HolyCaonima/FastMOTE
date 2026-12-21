/** Exercise the same Vulkan application used for play, with native validation enabled. */
import { readFileSync, mkdirSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { resolve } from 'node:path';
import assert from 'node:assert/strict';

mkdirSync('scratch',{recursive:true});
const app = resolve('FastMOTE.exe');
for (const mode of ['--verify','--check']) {
    const result = spawnSync(app,[mode,'--validation'],{cwd:'scratch', windowsHide:true});
    if (result.error) throw result.error;
    const log = readFileSync('scratch/native-check.log','utf8');
    console.log(log);
    assert.equal(result.status,0);
    assert.match(log,/Validation errors: 0/);
    if (mode === '--verify') assert.match(log,/PASS smoke-only/);
}
const images = [44,59,84,104,159,229,239].map(i=>{
    const pixels=readFileSync('scratch/vk-'+i+'.bmp');
    assert.equal(pixels.readInt32LE(18),960);
    assert.equal(pixels.readInt32LE(22),-540);
    const data=pixels.subarray(pixels.readUInt32LE(10));
    assert.equal(data.length,960*540*4);
    let max=0,min=255;
    for(let p=1;p<data.length;p+=4){max=Math.max(max,data[p]); min=Math.min(min,data[p]);}
    assert.ok(max-min>10,'Flat output in frame '+i);
    return data;
});
for(let i=1;i<images.length;i++) assert.ok(!images[i].equals(images[i-1]),'Frozen swapchain');
console.log('PASS 7 distinct Vulkan swapchain captures');
