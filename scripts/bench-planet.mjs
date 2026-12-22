/** Real command-buffer timestamps. The first 90 frames warm up terrain and pipelines. */
import { spawnSync } from 'node:child_process';
import { mkdirSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { load } from './idle.ts';

const quality = process.argv[2] ?? 'balanced';
if (!['fast','balanced','ultra'].includes(quality)) throw Error('Expected fast, balanced or ultra');
const before = await load();
if (!(Number.isFinite(before) && before <= 20)) {
    console.error('No timings collected. GPU busy or unknown',before);
    process.exit(2);
}
mkdirSync('scratch',{recursive:true});
const passes = process.argv.includes('--passes');
const smoke = process.argv.includes('--smoke');
const args = ['--benchmark', '--'+quality];
if (smoke) args.push('--smoke');
if (passes) args.push('--passes');
const job=spawnSync(resolve(process.env.FASTMOTE_EXE ?? 'FastMOTE.exe'),args,{cwd:'scratch',windowsHide:true});
if(job.error) throw job.error;
const log=readFileSync('scratch/native-bench.log','utf8');
if(job.status!==0) throw Error(log);
await new Promise(r=>setTimeout(r,3000));
const after=await load();
if(!(Number.isFinite(after) && after<=20)) {
    console.error('Discarding run. GPU busy or unknown',after);
    process.exit(2);
}
if (smoke && !log.includes('Route smoke')) throw Error('Smoke route unavailable. Rebuild FastMOTE.exe.');
const ms=[...log.matchAll(/^ms ([\d.]+)/gm)].map(m=>Number(m[1])).sort((a,b)=>a-b);
if(ms.length!==240 || ms[0]<=0) throw Error('Invalid GPU timestamps');
console.log(log.split('\n')[0],quality,smoke?'smoke':'descent','1920x1080', {before,after,frames:ms.length,median:ms[120],p95:ms[228]});
if (passes) {
    const samples = new Map();
    for (const [,name,value] of log.matchAll(/^pass (\S+) (\S+)/gm)) {
        if (!samples.has(name)) samples.set(name, []);
        samples.get(name).push(Number(value));
    }
    if (samples.get('shade')?.length !== ms.length) throw Error('Missing pass timestamps');
    if (smoke && samples.get('weather-soot')?.length !== ms.length) throw Error('Missing smoke compilation');
    for (const [name, values] of samples) {
        const mean = values.reduce((sum, x) => sum + x, 0) / ms.length;
        values.sort((a,b) => a-b);
        console.log(name, 'calls', values.length, 'mean ms/frame', mean.toFixed(3),
            'p95 ms/call', values[Math.floor(values.length*0.95)].toFixed(3));
    }
}
