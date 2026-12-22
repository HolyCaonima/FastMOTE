// Compare actual 960 by 540 swapchain images after the same native controls.
// Report pixel changes separately from linear-space transport errors.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const [first,second] = process.argv.slice(2);
if (!first || !second || first===second) throw Error('Supply two different capture directories');
function view(dir,index) {
    const bmp=readFileSync(join(dir,'vk-'+index+'.bmp'));
    assert.equal(bmp.readInt32LE(18),960);
    assert.equal(bmp.readInt32LE(22),-540);
    assert.equal(bmp.readUInt16LE(28),32);
    const pixels=bmp.subarray(bmp.readUInt32LE(10));
    assert.equal(pixels.length,960*540*4);
    return pixels;
}
// The original application predates the extra puff toggle and capture.
const prior=process.argv[4]==='--prior';
for (const frame of [44,53,56,59,84,104,159,219,229,232,239,251,263,275,287]) {
    if (prior && frame===219) continue;
    const a=view(first,frame), b=view(second,frame);
    const bins=new Uint32Array(256);
    let sum=0,peak=0;
    for (let i=0;i<a.length;i+=4) {
        let error=0;
        for (let j=i;j<i+3;j++) {
            const d=Math.abs(a[j]-b[j]);
            sum+=d;
            error=Math.max(error,d);
        }
        bins[error]++;
        peak=Math.max(peak,error);
    }
    const pixels=a.length/4;
    function percentile(p) {
        let count=0;
        for (let i=0;i<bins.length;i++) {
            count+=bins[i];
            if (count>=p*pixels) return i;
        }
    }
    console.log(JSON.stringify({frame,pixels,changed:pixels-bins[0],mean:sum/(3*pixels),
        p95:percentile(0.95),p99:percentile(0.99),peak}));
}
