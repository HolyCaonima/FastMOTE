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
const job=spawnSync(resolve('FastMOTE.exe'),['--benchmark','--'+quality],{cwd:'scratch',windowsHide:true});
if(job.error) throw job.error;
const log=readFileSync('scratch/native-bench.log','utf8');
if(job.status!==0) throw Error(log);
await new Promise(r=>setTimeout(r,3000));
const after=await load();
if(!(Number.isFinite(after) && after<=20)) {
    console.error('Discarding run. GPU busy or unknown',after);
    process.exit(2);
}
const ms=[...log.matchAll(/^ms ([\d.]+)/gm)].map(m=>Number(m[1])).sort((a,b)=>a-b);
if(ms.length!==240 || ms[0]<=0) throw Error('Invalid GPU timestamps');
console.log(log.split('\n')[0],quality,'1920x1080', {before,after,frames:ms.length,median:ms[120],p95:ms[228]});
