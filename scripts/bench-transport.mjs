// Compare binaries on the identical native route. Keep diagnostic passes
// out of the frame series. Every attempt goes through both idle checks.
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';

const [, , prior, current, march] = process.argv;
const paths = { prior, current, march };
for (const file of Object.values(paths)) {
    if (!file || !existsSync(file)) throw Error('Expected paths to the previous, current and march executables');
}
const binaries = Object.fromEntries(Object.entries(paths).map(([name,file])=>[name,resolve(file)]));
if (new Set(Object.values(binaries)).size !== 3) throw Error('Use three distinct builds');
mkdirSync('scratch',{recursive:true});
const resume = process.argv[5]==='--resume';
const folder = resume ? resolve(process.argv[6]) : mkdtempSync('scratch/transport-');
console.log(folder);
const hashes = Object.fromEntries(Object.entries(binaries).map(([name,file])=>
    [name,createHash('sha256').update(readFileSync(file)).digest('hex')]));
if (new Set(Object.values(hashes)).size !== 3) throw Error('Identical builds at different paths');
// A long wait for the idle card can interrupt a series. Only continue
// the original order with the exact same binaries and complete pairs
// of reports and timestamps. Never replace an accepted measurement.
const saved = file => JSON.parse(readFileSync(folder+'/'+file+'.json','utf8'));
if (resume) {
    const before = saved('hashes');
    for (const key of Object.keys(hashes)) {
        if (hashes[key]!==before[key]) throw Error('Build changed since the first measurement');
    }
} else {
    writeFileSync(folder+'/builds.json',JSON.stringify(binaries,null,2));
    writeFileSync(folder+'/hashes.json',JSON.stringify(hashes,null,2));
}
const rows = resume && existsSync(folder+'/runs.json') ? saved('runs') : [];
let cursor = 0;
async function run(name, route, round) {
    const label = [route,round,name].join('-');
    const priorRun = rows[cursor++];
    if (priorRun) {
        if (priorRun.name!==name || priorRun.route!==route || priorRun.round!==round ||
            !existsSync(folder+'/'+label+'.log') || !existsSync(folder+'/'+label+'.txt')) {
            throw Error('Missing or out of order record at '+label);
        }
        return;
    }
    const args = ['scripts/bench-planet.mjs','balanced'];
    if (route==='smoke') args.push('--smoke');
    if (round==='passes') args.push('--passes');
    for (let retry=0; ; retry++) {
        const job = spawnSync(process.execPath,args,{
            windowsHide:true, encoding:'utf8', env:{...process.env,FASTMOTE_EXE:binaries[name]},
        });
        if (job.error) throw job.error;
        if (job.status===2 && retry<8) {
            console.warn(label,job.stderr.trim());
            await wait(5000);
            continue;
        }
        if (job.status!==0) throw Error(job.stderr || 'Benchmark failed');
        // Preserve each accepted time series before the next native run.
        // Rejected runs never contribute frames or pass samples.
        const native = readFileSync('scratch/native-bench.log','utf8');
        if (!native.includes('Route '+route)) throw Error('Wrong camera route');
        writeFileSync(folder+'/'+label+'.log',native);
        writeFileSync(folder+'/'+label+'.txt',job.stdout);
        const fields = Object.fromEntries(Array.from(job.stdout.matchAll(/(before|after|frames|median|p95): ([0-9.]+)/g),
            ([,k,v])=>[k,Number(v)]));
        if (fields.frames!==240 || !fields.median || !fields.p95) throw Error('Incomplete series');
        console.log(label,fields.median,fields.p95);
        rows.push({name,route,round,...fields});
        writeFileSync(folder+'/runs.json',JSON.stringify(rows,null,2));
        break;
    }
}

for (const round of [1,2,3,4,5,'passes']) {
    for (const route of ['smoke','descent']) {
        // The two current builds differ only on rays that encounter smoke.
        const order = route==='smoke' ? ['prior','current','march'] : ['prior','current'];
        if (round%2===0) order.reverse();
        for (const name of order) await run(name,route,round);
    }
}

const report=spawnSync(process.execPath,[fileURLToPath(new URL('./report-transport.mjs',import.meta.url)),folder],
    {encoding:'utf8',windowsHide:true});
if(report.status!==0) throw Error(report.stderr);
writeFileSync(folder+'/summary.md',report.stdout);
console.log(report.stdout);
