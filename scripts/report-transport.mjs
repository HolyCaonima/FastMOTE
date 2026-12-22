// Report paired whole-frame medians and p95 separately from timestamps
// gathered with per-pass instrumentation. Refuse incomplete or busy runs.
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { descent } from '../src/world/flight.ts';

const dir=process.argv[2];
const read=name=>readFileSync(join(dir,name),'utf8');
const rows=JSON.parse(read('runs.json'));
const middle=a=>a.slice().sort((a,b)=>a-b)[Math.floor(a.length/2)];
function stats(a) {
    const median=middle(a);
    const mad=middle(a.map(v=>Math.abs(v-median)));
    return median.toFixed(4)+' ± '+mad.toFixed(4);
}
assert.equal(rows.length,30);
const devices=new Set();
const stages=new Map();
console.log('| Route and build | 1 | 2 | 3 | 4 | 5 | Median ± MAD |');
console.log('| --- | ---: | ---: | ---: | ---: | ---: | ---: |');
for (const route of ['smoke','descent']) {
    const names=route==='smoke' ? ['prior','current','march'] : ['prior','current'];
    for(const name of names) {
        const group=rows.filter(r=>r.route===route && r.name===name);
        const record=round=>{
            const matches=group.filter(r=>r.round===round);
            assert.equal(matches.length,1);
            const r=matches[0];
            assert.ok(r.before>=0 && r.before<=20 && r.after>=0 && r.after<=20 && r.frames===240);
            assert.ok(r.median>0 && r.p95>=r.median);
            const raw=read([route,round,name].join('-')+'.txt');
            devices.add(raw.split(/[\r\n]/)[0].trim());
            assert.ok(raw.includes('balanced '+route+' 1920x1080'));
            assert.ok(raw.includes('median: '+r.median) && raw.includes('p95: '+r.p95));
            assert.equal(raw.includes('pass ') || raw.includes('mean ms/frame'),round==='passes');
            if (existsSync(join(dir,'hashes.json'))) {
                const times=read([route,round,name].join('-')+'.log');
                const ms=Array.from(times.matchAll(/^ms ([\d.]+)/gm),m=>Number(m[1])).sort((a,b)=>a-b);
                assert.equal(ms.length,r.frames);
                assert.equal(ms[120],r.median);
                assert.equal(ms[228],r.p95);
                assert.ok(times.includes('Route '+route));
            }
            return {r,raw};
        };
        const groupRuns=[1,2,3,4,5].map(i=>record(i).r);
        for(const metric of ['median','p95']) {
            const values=groupRuns.map(r=>r[metric]);
            console.log('| '+route+' '+name+' '+metric+' | '+values.map(t=>t.toFixed(4)).join(' | ')+' | '+stats(values)+' |');
        }
        const {raw}=record('passes');
        stages.set(route+' '+name,new Map(Array.from(
            raw.matchAll(/^(\S+) calls (\d+) mean ms\/frame ([\d.]+) p95 ms\/call ([\d.]+)/gm),
            ([,pass,count,mean,p95])=>[pass,count+' / '+mean+' / '+p95])));
    }
}
assert.equal(devices.size,1);
console.log('\n'+[...devices][0]+', Balanced, 1920 × 1080. Whole frames in ms. MAD is the median absolute deviation.');
console.log('\nEach pass entry gives calls / mean ms per frame / p95 ms per call from a separate diagnostic run.\n');
const table=[...stages.values()];
const names=[...new Set(table.flatMap(passes=>[...passes.keys()]))].sort();
console.log('| Pass | '+[...stages.keys()].join(' | ')+' |');
console.log('| --- |'+table.map(()=>' ---: |').join(''));
for(const name of names) {
    console.log('| '+name+' | '+table.map(passes=>passes.get(name) ?? 'n/a').join(' | ')+' |');
}

// Advance the same 24-second flight in 0.1 s increments. Native timestamps
// are printed only after that frame's fence. Keep runs independent.
if (existsSync(join(dir,'hashes.json'))) {
    const flight = name => [1,2,3,4,5].map(round=>{
        const raw=read('descent-'+round+'-'+name+'.log');
        return Array.from(raw.matchAll(/^ms ([\d.]+)/gm),m=>Number(m[1]));
    });
    const before=flight('prior'), after=flight('current');
    const times=(runs,i)=>runs.map(series=>middle(series.slice(i*24,(i+1)*24)));
    const metres=u=>Number(descent(u)[0].toFixed(1));
    console.log('\nEach row covers 24 successive descent frames. Heights are above the landing.');
    console.log('Times are medians of five run medians in ms. Changes are paired within each round.');
    console.log('The last column counts rounds where the new median was lower.\n');
    console.log('| Height range in m | Prior | Current | Median paired change | Faster rounds |');
    console.log('| --- | ---: | ---: | ---: | ---: |');
    for(let i=0;i<10;i++) {
        const a=times(before,i), b=times(after,i);
        const delta=b.map((value,j)=>value-a[j]);
        const heights=metres((24*i+1)/240)+' to '+metres((i+1)/10);
        const values=[middle(a),middle(b),middle(delta)].map(v=>v.toFixed(4));
        console.log('| '+heights+' | '+values.join(' | ')+' | '+delta.filter(v=>v<0).length+'/5 |');
    }
}
