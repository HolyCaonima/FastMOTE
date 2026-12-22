// Compare the live integrated field to dense independent samples. Keep
// this readback out of the application and benchmark command buffers.
import {bind,computeProgram} from '../src/gpu/programs.ts';

export async function runProbe(device,test,group,output,read,bytes,x,y=1,z=1) {
    const encoder=device.createCommandEncoder();
    const pass=encoder.beginComputePass();
    pass.setPipeline(test);
    pass.setBindGroup(0,group);
    pass.dispatchWorkgroups(x,y,z);
    pass.end();
    encoder.copyBufferToBuffer(output,0,read,0,bytes);
    device.queue.submit([encoder.finish()]);
    await read.mapAsync(GPUMapMode.READ);
    const data=new Float32Array(read.getMappedRange(0,bytes).slice(0));
    read.unmap();
    if(!data.every(Number.isFinite)) throw Error('Non-finite optical probe');
    return data;
}

function airReference(x,y,haze) {
    const R=6371, top=100, chord=Math.sqrt(top*(2*R+top));
    const rho=y*chord/63;
    const h=Math.hypot(R,rho)-R;
    const d=top-h+x*(rho+chord-top+h)/255;
    const mu=Math.max(-1,Math.min(1,(chord*chord-rho*rho-d*d)/(2*(R+h)*d)));
    const impact=(R+h)*Math.sqrt(1-mu*mu);
    let gas=0, dust=0, ozone=0;
    const ds=d/4096;
    for (let i=0;i<4096;i++) {
        const height=Math.max(0,Math.hypot(impact,(R+h)*mu+(i+0.5)*ds)-R);
        gas+=Math.exp(-height/8);
        dust+=Math.exp(-height/1.2);
        ozone+=Math.max(0,1-Math.abs(height-25)/15);
    }
    return Math.exp(-ds*(0.013558*gas+1.11*0.003996*haze*dust+0.001881*ozone));
}

export async function verifyOptics(gpu,renderer,output,read,assert,console) {
    const n=8192;
    const {device}=gpu;
    const {tree,smoke}=renderer.fog.passes;
    const test=await computeProgram(gpu,'weather-integral-test');
    const group=bind(gpu,test,renderer.uniform,tree.atlas,null,tree.envelopes,
        smoke.soot,null,smoke.blocks,output,renderer.air.looks[0],tree.nodes);
    const data=await runProbe(device,test,group,output,read,n*112,n/64);
    let litPixels=0, displayError=0;
    const jumps=[[],[]];
    let coarseExcess=0, transmissionExcess=0, longWet=0;
    let peak=0, crossed=0, missed=0, gate=0, gateMAE=0, inverse=0;
    let parent=0, fine=0, rejected=0, excess=0, soot=0, sootError=0, air=0, samples=0;
    for(let i=0;i<n;i++) {
        const offset=16*i;
        const section=24*n+4*i;
        for (let j=0;j<2;j++) {
            const metres=j===0?280:360;
            const reference=Math.exp(-metres*data[section+j+2]);
            if(reference<0.99) litPixels++;
            displayError=Math.max(displayError,Math.abs(Math.exp(-metres*data[section+j])-reference));
        }
        const a=16*n+4*i,b=a+4*n;
        const cloud=data[a+1], mist=data[a+2], h=data[a];
        peak=Math.max(peak,Math.abs(cloud-data[b+2]),Math.abs(mist-data[b+3]));
        const difference=Math.abs(data[a+3]-data[b+1]);
        gate=Math.max(gate,difference);
        gateMAE+=difference/n;
        inverse=Math.max(inverse,data[b]);
        if(cloud>0 && cloud<1) crossed++;
        if((h<0 || h>1) && cloud>0.02) missed++;
        for (const j of [offset,offset+4]) {
            const budget=j===offset?0.00018:0.0004;
            if(data[j+1]<0) { rejected++; continue; }
            assert.ok(data[j+1]<=budget+1e-7 && data[j]>=0,'Invalid depth interval');
            const delta=Math.abs(data[j]-data[j+3]);
            const residual=delta-data[j+1];
            if(i<4096) excess=Math.max(excess,residual);
            else {
                // A rounding error in cell coordinates acts over kilometres.
                // Bound relative depth in opaque cells and absolute T everywhere.
                coarseExcess=Math.max(coarseExcess,residual/Math.max(1,data[j+3]));
                const t=Math.abs(Math.exp(-data[j])-Math.exp(-data[j+3]));
                transmissionExcess=Math.max(transmissionExcess,t-data[j+1]);
                if(data[j+3]>0.01) longWet++;
            }
            if(data[j+3]>0.0001) {
                const levels=data[j+2];
                const hist=jumps[Number(j!==offset)];
                hist[levels]=(hist[levels]??0)+1;
                if(levels>0) parent++;
                else fine++;
            }
        }
        const actual=data[offset+8], truth=data[offset+10];
        if(truth>0.01) soot++;
        sootError=Math.max(sootError,Math.abs(Math.exp(-actual)-Math.exp(-truth)));
        assert.ok(actual>=0 && data[offset+9]>=0 && data[offset+9]<=1.701*actual,'Bad plume moment');
        if(i<4096 && ((i%256)%32===0 || i%256===255)) {
            const value=airReference(i%256,4*Math.floor(i/256),renderer.look.haze);
            air=Math.max(air,Math.abs(data[offset+13]-value));
            samples++;
        }
    }
    console.log('Optical section',{litPixels,displayError});
    assert.ok(litPixels>500 && displayError<0.0011,'Near section differs from the resolved field');
    console.log('Bank profiles',{peak,crossed,missed,gate,gateMAE,inverse});
    assert.ok(inverse<0.000002,'Deep light mapping failed to invert');
    assert.ok(gate<0.0001 && gateMAE<0.000005,'Cloud edge differs from joint integration');
    assert.ok(peak<0.00002 && crossed>500 && missed>100,'Vertical bank integral differs from quadrature');
    console.log('Optical chords',{n,jumps,parent,fine,rejected,excess,coarseExcess,transmissionExcess,longWet,soot,sootError,air,samples});
    assert.ok(jumps.every(hist=>hist.slice(2).reduce((a,b)=>a+b,0)>100),'No multi-level wet chords');
    assert.ok(parent>100 && fine>100 && rejected<n,'Trivial water hierarchy');
    assert.ok(longWet>100 && coarseExcess<0.00001 && transmissionExcess<0.00001,'Coarse chord error');
    assert.ok(excess<0.00001,'Water bound plus quadrature tolerance exceeded');
    assert.ok(soot>100 && sootError<0.0001,'Plume traversal differs from fine field');
    assert.ok(air<0.001,'Radial transmission table differs from quadrature');
    console.log('PASS optical field integrals');
}

// Compare both the scattering and the direct background transmission.
export async function verifySky(gpu,renderer,output,read,assert,console) {
    const {device}=gpu;
    const [through,many,,added,left]=renderer.air.looks;
    const linear=device.createSampler({magFilter:'linear',minFilter:'linear'});
    const test=await computeProgram(gpu,'weather-sky-test');
    const group=bind(gpu,test,renderer.uniform,through,many,added,left,linear,output);
    const n=4096;
    const data=await runProbe(device,test,group,output,read,n*16,n/64);
    let mean=0, light=0, trans=0, grazing=0, solar=0;
    for(let i=0;i<n;i++) {
        if(data[i*4+2]<0.025) grazing++;
        if(data[i*4+3]===1) solar++;
        mean+=data[i*4]/n;
        light=Math.max(light,data[i*4]);
        trans=Math.max(trans,data[i*4+1]);
    }
    console.log('Sky directions',{n,mean,light,trans,grazing,solar});
    assert.ok(grazing>100 && solar>=n/32,'Missing horizon or direct sun samples');
    assert.ok(mean<0.001 && light<0.01 && trans<0.005,'Angular sky interpolation error');
}

// Compare debug transmission from the actual opaque pass to rays with
// the same pixel footprint. Skip rays that miss the inner shell.
export async function verifyShell(gpu,renderer,output,read,assert,console,image,height) {
    const {device}=gpu;
    const {grain,referenceWorld}=renderer.fog.passes;
    const test=await computeProgram(gpu,'weather-reference',{entry:'shell',constants:{stride:2}});
    const group=bind(gpu,test,renderer.uniform,grain,renderer.fog.bindings.repeat,renderer.hullDepth.createView(),
        output,null,referenceWorld,renderer.seen);
    const data=await runProbe(device,test,group,output,read,64*36*4,8,9);
    let n=0, wet=0, mae=0, bias=0;
    const errors=[];
    for(let i=0;i<data.length;i++) {
        if(data[i]===-1) continue;
        const x=i%64*10+5, y=Math.floor(i/64)*10+5;
        const diff=image[x+640*y]-data[i];
        n++;
        if(data[i]<0.99) wet++;
        errors.push(Math.abs(diff));
        bias+=diff;
        mae+=Math.abs(diff);
    }
    errors.sort((a,b)=>a-b);
    const p95=errors[Math.floor(n*0.95)];
    console.log('Orbital T',{height,n,wet,mae:mae/n,bias:bias/n,p95});
    assert.ok(n>900 && wet>500 && Number.isFinite(mae),'Missing orbital reference rays');
    const bound=height>=600000 ? 0.002 : 0.010;
    assert.ok(mae/n<bound && p95<4*bound,'Orbital transmission regression');
}

// Count only intervals where the generator supplies measurable extinction.
export async function verifyChords(gpu,renderer,output,read,assert,console,pose) {
    const {device}=gpu;
    const {grain,repeat,world,directory}=renderer.fog.bindings;
    const {field,tree}=renderer.fog.passes;
    const test=await computeProgram(gpu,'weather-probe',{entry:'chords'});
    const group=bind(gpu,test,renderer.uniform,grain,repeat,world,field,null,null,output,
        null,null,tree.nodes,tree.atlas,null,directory,tree.envelopes);
    const n=48*256;
    const data=await runProbe(device,test,group,output,read,n*16,n/64);
    let treeHits=0, jump=0, leaf=0, mae=0, compiled=0, worst=0, wet=0;
    for(let i=0;i<data.length;i+=4) {
        const delta=Math.abs(Math.exp(-data[i])-Math.exp(-data[i+1]));
        mae+=delta/n;
        worst=Math.max(worst,delta);
        if(data[i+2]>=0) compiled+=delta/n;
        if(data[i+1]<0.0001) continue;
        wet++;
        if(data[i+2]<0) leaf++;
        else treeHits++;
        if(data[i+3]>=2) jump++;
    }
    console.log('Camera intervals',pose,{n,wet,treeHits,jump,leaf,mae,compiled,worst});
    assert.ok(treeHits>1000 && jump>20 && leaf>1000,'Missing wet camera paths');
    const long=await computeProgram(gpu,'weather-probe',{entry:'long_chords'});
    const far=bind(gpu,long,renderer.uniform,grain,repeat,world,field,null,null,output,
        null,null,tree.nodes,tree.atlas,null,directory,tree.envelopes);
    const knots=4096;
    const d=await runProbe(device,long,far,output,read,knots*16,knots/64);
    let supported=0, occupied=0, accepted=0, peak=0;
    for(let i=0;i<d.length;i+=4) {
        supported+=d[i+3];
        if(d[i+1]>0.0001) occupied++;
        if(d[i+2]) {
            accepted++;
            peak=Math.max(peak,Math.abs(Math.exp(-d[i])-Math.exp(-d[i+1])));
        }
    }
    console.log('Regional candidates',pose,{knots,supported,occupied,accepted,peak});
    assert.ok(occupied>0 && peak<0.01,'Bad regional chord');
    assert.ok(compiled<0.00015 && mae<0.002 && worst<0.10,'Camera chord differs from procedural field');
}

export async function verifySun(gpu,renderer,output,read,assert,console,low) {
    const {device}=gpu;
    const {grain,repeat,world,directory}=renderer.fog.bindings;
    const test=await computeProgram(gpu,'weather-probe',{entry:'distant_sun'});
    const group=bind(gpu,test,renderer.uniform,grain,repeat,world,null,null,null,output,
        null,null,null,null,null,directory);
    const n=96*96;
    const data=await runProbe(device,test,group,output,read,n*3*16,12,12,3);
    for(let k=0;k<3;k++) {
        let wet=0, mae=0, prior=0, bias=0;
        for(let i=4*n*k;i<4*n*(k+1);i+=4) {
            if(data[i]<0.99) wet++;
            mae+=Math.abs(data[i]-data[i+1])/n;
            prior+=Math.abs(data[i]-data[i+2])/n;
            bias+=(data[i+1]-data[i])/n;
        }
        console.log('Remote sunlight',{low,width:data[4*n*k+3],wet,mae,prior,bias});
        assert.ok(wet>1000 && mae<0.90*prior && mae<0.18,'Distant solar transmission regression');
    }
}

export async function verifyPrefix(gpu,renderer,output,read,assert,console,height,local=false) {
    const {device}=gpu;
    const [through,many,,added,left]=renderer.air.looks;
    const linear=device.createSampler({magFilter:'linear',minFilter:'linear'});
    const test=await computeProgram(gpu,'weather-sky-test',{entry:local?'local_air':'radial'});
    const group=bind(gpu,test,renderer.uniform,through,many,added,left,linear,output);
    const n=4096;
    const data=await runProbe(device,test,group,output,read,n*16,n/64);
    let mean=0, trans=0, peak=0, worst=0,index=0;
    const errors=[];
    for(let i=0;i<n;i++) {
        mean+=data[i*4]/n;
        peak=Math.max(peak,data[i*4]);
        trans+=data[i*4+1]/n;
        if (data[i*4+1]>worst) { worst=data[i*4+1]; index=i; }
        errors.push(data[4*i+1]);
    }
    errors.sort((a,b)=>a-b);
    const p95=errors[Math.floor(n*0.95)];
    if (local) {
        console.log('Local air',{height,mean,peak,trans,worst,mu:data[4*index+2],km:data[4*index+3],p95});
        const horizon=height===30200;
        assert.ok(mean<0.0007 && peak<0.008 && trans<(horizon?0.0025:0.0013) &&
            p95<(horizon?0.009:0.004) && worst<(horizon?0.03:0.01),'Local air prefix error');
        return;
    }
    console.log('Radial air',{height,mean,peak,trans,worst,index,alt:data[index*4+2],p95});
    assert.ok(mean<0.001 && peak<0.008 && trans<0.001 && worst<0.006,'Radial air error');
}

export async function verifyReceivers(gpu,renderer,output,read,assert,console) {
    const {device}=gpu;
    const {near,optical,repeat}=renderer.fog.bindings;
    const linear=device.createSampler({magFilter:'linear',minFilter:'linear'});
    const test=await computeProgram(gpu,'weather-integral-test',{entry:'receivers'});
    const group=bind(gpu,test,renderer.uniform,null,null,null,renderer.fog.passes.smoke.soot,
        null,null,output,null,null,near,optical,linear,repeat);
    const n=4096;
    const data=await runProbe(device,test,group,output,read,n*32,n/64);
    for(const [name,index] of [['camera',0],['behind',4],['inside',4]]) {
        let count=0,wet=0,sum=0,old=0;
        const errors=[];
        for(let i=0;i<n;i++) {
            if(index && (i%2===0)!==(name==='behind')) continue;
            const j=8*i+index;
            const truth=data[j+1];
            if(truth<0.97) wet++;
            count++;
            const e=Math.abs(truth-data[j]);
            errors.push(e);
            sum+=e;
            old+=Math.abs(truth-(index ? 1 : data[j+2]));
        }
        errors.sort((a,b)=>a-b);
        console.log('Plume receiver',name,{count,wet,mae:sum/count,prior:old/count,p95:errors[Math.floor(0.95*count)],peak:errors[count-1]});
        assert.ok(wet>150 && sum<0.3*old && sum/count<0.016,'Inaccurate finite smoke prefix '+name);
    }
}
