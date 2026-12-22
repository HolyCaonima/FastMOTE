// Arbitrary starts, directions, support-entry events and inverse depth.
// The reference reads every vertex without the tree, DDA or sun table.
import {bind,computeProgram} from '../src/gpu/programs.ts';
import {opticalResources,opticalQueries,resultLayout,Outcome,Trace} from '../src/gpu/optical.ts';
import {verifyEdges} from './verify-edges.js';
import {runProbe} from './verify-optics.js';

export async function verifyTransport(gpu,renderer,camera,output,read,assert,console) {
    const {device}=gpu, fog=renderer.fog;
    const rays=256, n=8*rays;
    const q=opticalQueries(n);
    const allocate=size=>device.createBuffer({size,usage:GPUBufferUsage.STORAGE|GPUBufferUsage.COPY_DST});
    const beam=allocate(q.bytes.byteLength);
    const oracle=allocate(rays*32);
    const view=camera.view();
    const site=fog.source.map((x,k)=>x-view.eye[k]);
    const normal=view.eye.map(v=>v/Math.hypot(...view.eye));
    const wet=new Float32Array(8*rays);
    const sky=new Float32Array(8*rays);
    const finite=new Float32Array(8*rays);
    const mixture=new Float32Array(12*rays);
    let seed=1877;
    const unit=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
    for(let j=0;j<rays;j++) {
        const v=[unit()-0.5,unit()-0.5,unit()-0.5];
        const dir=v.map(x=>x/Math.hypot(...v));
        const length=0.8+2.8*unit(), h=unit()*1.25;
        const start=j%2 ? 0.15 : 0;
        const origin=site.map((x,k)=>x+normal[k]*h+0.42*(unit()-0.5)-dir[k]*(length*0.5+start));
        const end=start+length;
        finite.set([...origin,start,...dir,end],j*8);
        const mu=(j%16/16)**2;
        const upwards=normal.map((v,k)=>mu*v+Math.sqrt(1-mu*mu)*fog.direction[k]);
        const height=normal.map(v=>v*Math.floor(j/16)*900);
        const distance=75000-1000*(j%8);
        sky.set([...height,300,...upwards,distance],j*8);
        for(let mode=0;mode<8;mode++) {
            const i=j+rays*mode;
            if(mode===7) {
                const base=normal.map(v=>v*(2+j%12));
                wet.set([...base,0.25,...dir,72.25],8*j);
                q.set('origin',base,i);
                q.set('direction',dir,i);
                q.set('start',0.25,i);
                q.set('end',72.25,i);
                q.set('width',4,i);
                q.set('tolerance',[0.001,0.003],i);
                q.set('position_error',0.01,i);
                q.set('flags',Trace.water,i);
                continue;
            }
            if(mode===6) {
                q.set('origin',height,i);
                q.set('direction',upwards,i);
                q.set('start',300,i);
                q.set('end',distance,i);
                q.set('tolerance',[0.0005,0.001],i);
                q.set('position_error',0.5,i);
                q.set('background',1,i);
                q.set('flags',Trace.air|Trace.light,i);
                continue;
            }
            const reverse=mode===2;
            q.set('origin',reverse ? origin.map((x,k)=>x+dir[k]*end) : origin,i);
            q.set('direction',reverse ? dir.map(x=>-x) : dir,i);
            q.set('start',reverse ? 0 : start,i);
            q.set('end',reverse ? length : end,i);
            q.set('collision',mode===1 ? 0.12 : 0,i);
            q.set('width',mode>=3 ? 0.001*(j%8) : 0,i);
            q.set('slope',mode>=3 ? 0.0002 : 0,i);
            q.set('tolerance',[0.001,0.003],i);
            q.set('position_error',0.0002,i);
            q.set('background',1,i);
            if (mode===4) mixture.set([...origin,start,...dir,end,0.001*(j%8),0.0002],j*12);
            const all=Trace.air|Trace.smoke|Trace.water;
            q.set('flags',[Trace.smoke,Trace.smoke,Trace.smoke,all,all|Trace.light,all&~Trace.smoke][mode],i);
        }
    }
    device.queue.writeBuffer(oracle,0,finite);
    const reference=await computeProgram(gpu,'weather-integral-test',{entry:'free_paths'});
    const group=bind(gpu,reference,renderer.uniform,null,null,null,fog.passes.smoke.soot,null,null,
        output,null,null,null,null,null,null,null,null,oracle);
    const truth=await runProbe(device,reference,group,output,read,16*rays,rays/32);
    device.queue.writeBuffer(oracle,0,sky);
    const air=await computeProgram(gpu,'weather-sky-test',{entry:'finite_air'});
    const linear=device.createSampler({magFilter:'linear',minFilter:'linear'});
    const groupSky=bind(gpu,air,renderer.uniform,renderer.air.looks[0],renderer.air.looks[1],
        null,null,linear,output,oracle);
    const referenceSky=await runProbe(device,air,groupSky,output,read,32*rays,rays/64);
    device.queue.writeBuffer(oracle,0,wet);
    const water=await computeProgram(gpu,'weather-probe',{entry:'finite_water'});
    const {grain,repeat,world,directory}=fog.bindings;
    const groupWater=bind(gpu,water,renderer.uniform,grain,repeat,world,fog.passes.field,null,oracle,
        output,null,null,null,null,null,directory);
    const referenceWater=await runProbe(device,water,groupWater,output,read,16*rays,rays/64);
    const record=await fog.batch(renderer.uniform,renderer.air,beam,output);
    device.queue.writeBuffer(beam,0,q.bytes);
    const e=device.createCommandEncoder();
    record(e);
    const bytes=n*resultLayout.size;
    e.copyBufferToBuffer(output,0,read,0,bytes);
    device.queue.submit([e.finish()]);
    await read.mapAsync(GPUMapMode.READ);
    const data=read.getMappedRange(0,bytes).slice(0);
    read.unmap();
    // Re-run the same paths with counters compiled into a separate kernel.
    const counts=device.createBuffer({size:n*16,usage:GPUBufferUsage.STORAGE|GPUBufferUsage.COPY_SRC});
    const audit=await computeProgram(gpu,'weather-trace',{entry:'costs'});
    const resources=opticalResources(gpu,renderer.uniform,renderer.air,fog.passes,beam,output);
    const counterGroup=bind(gpu,audit,...resources,counts);
    const cost=await runProbe(device,audit,counterGroup,counts,read,n*16,n/32);
    const usage=new Uint32Array(cost.buffer);
    const costs=[];
    for(let group=0;group<n/rays;group++) {
        const sum=[0,0,0,0];
        for(let j=4*group*rays;j<4*(group+1)*rays;j++) sum[j%4]+=usage[j];
        costs.push(sum);
    }
    console.log('Query costs',costs);
    assert.ok(costs[0][0]===8*costs[0][3] && costs[0][3]>0 && costs[6][1]>0 && costs[6][0]===0 && costs[7][2]>0,
        'Unexpected field loads');
    const f=new Float32Array(data),u=new Uint32Array(data);
    const get=(i,key,k=0)=>{
        const field=resultLayout.fields[key];
        return (field.whole?u:f)[(i*resultLayout.size+field.offset)/4+k];
    };
    let peak=0,reverse=0,hits=0,position=0,energy=0,product=0,modeError=0;
    const totals={pieces:0,splits:0,lattice:0,jumps:0,material:0,lighting:0};
    let peakWater=0,meanWater=0,wetRays=0,outside=0,worstRay=0;
    let failed=0,over=0,airT=0,airL=0,meanL=0,meanT=0,airSteps=0;
    for(let i=0;i<n;i++) {
        const status=get(i,'status');
        if(status&(Outcome.invalid|Outcome.incomplete|Outcome.solid)) {
            failed++;
            if(failed<4) console.log('Unfinished connection',{i,status,distance:get(i,'distance'),pieces:get(i,'pieces')});
        }
        if(status&Outcome.unresolved) over++;
        for(const key of Object.keys(totals)) totals[key]+=get(i,key);
        if(i>=7*rays) {
            const value=referenceWater[4*(i-7*rays)];
            const delta=Math.abs(get(i,'transmission')-value);
            if(value<0.99) wetRays++;
            meanWater+=delta/rays;
            if(delta>0.001) outside++;
            if(delta>peakWater) worstRay=i-7*rays;
            peakWater=Math.max(peakWater,delta);
        } else if(i>=6*rays) {
            const row=8*(i-6*rays);
            airSteps+=get(i,'pieces');
            for(let k=0;k<3;k++) {
                const dt=Math.abs(get(i,'transmission',k)-referenceSky[row+k]);
                const dl=Math.abs(get(i,'radiance',k)-referenceSky[row+4+k]);
                airT=Math.max(airT,dt);
                airL=Math.max(airL,dl);
                meanT+=dt/(3*rays);
                meanL+=dl/(3*rays);
            }
        }
        if(i>=rays) continue;
        const tr=get(i,'transmission');
        peak=Math.max(peak,Math.abs(tr-truth[4*i]));
        reverse=Math.max(reverse,Math.abs(tr-get(i+2*rays,'transmission')));
        const collision=!!(get(i+rays,'status')&Outcome.collision);
        assert.equal(collision,truth[4*i+2]>=0.12);
        if(collision) {
            hits++;
            position=Math.max(position,Math.abs(get(i+rays,'distance')-truth[4*i+1]));
        }
        for(let k=0;k<3;k++) {
            const combined=get(i+3*rays,'transmission',k);
            const l=get(i+4*rays,'radiance',k);
            assert.ok(l>=0 && Number.isFinite(l) && combined>=0 && combined<=1,'Bad optical response');
            energy+=l;
            modeError=Math.max(modeError,Math.abs(combined-get(i+4*rays,'transmission',k)));
            product=Math.max(product,Math.abs(combined-tr*get(i+5*rays,'transmission',k)));
        }
    }
    console.log('World connections',{n,peak,reverse,hits,position,product,energy,modeError,failed,over,...totals});
    console.log('Oblique air',{rays,airSteps,airT,airL,meanT,meanL});
    console.log('Oblique water',{rays,wetRays,meanWater,peakWater,outside,worstRay});
    assert.ok(wetRays>100 && meanWater<0.002 && peakWater<=0.001 && outside===0,'Oblique water error');
    assert.ok(airT<0.0005 && airL<0.001,'Oblique air error');
    assert.ok(!failed && !over && hits>30 && position<0.001 && peak<0.0001 && reverse<0.0001,'Finite transport error');
    assert.ok(energy>0 && product<0.002 && modeError<0.002 && totals.lattice>0,'Mixed optical response error');
    // Keep the oracle independent of the adaptive solver's record layout.
    device.queue.writeBuffer(beam,0,mixture);
    const dense=await computeProgram(gpu,'weather-mixed-test');
    const skip=[6,7,8,10];
    const inputs=resources.map((v,i)=>skip.includes(i) ? null : v);
    const mixedGroup=bind(gpu,dense,...inputs);
    const direct=await runProbe(device,dense,mixedGroup,output,read,64*rays,rays/32,2);
    for(const [key,offset,limit] of [['transmission',0,0.001],['radiance',4,0.003]]) {
        const errors=[];
        let mean=0,refinement=0,misses=0;
        for(let j=0;j<rays;j++) {
            let error=0;
            for(let k=0;k<3;k++) {
                const index=16*j+offset+k;
                const truth=direct[index+8];
                refinement=Math.max(refinement,Math.abs(truth-direct[index]));
                const e=Math.abs(truth-get(4*rays+j,key,k));
                mean+=e/(3*rays);
                error=Math.max(error,e);
            }
            if(error>limit) misses++;
            errors.push(error);
        }
        errors.sort((a,b)=>a-b);
        console.log('Mixed reference',key,{rays,mean,p95:errors[Math.floor(0.95*rays)],peak:errors[rays-1],refinement,misses});
        assert.ok(refinement<0.0001 && misses===0,'Mixture differs from dense '+key);
    }
    await verifyEdges(device,record,q,beam,output,read,view,site,normal,renderer.look.haze,assert,console);
}
