// Compare a finite visibility request with a dense walk on the unpaged
// cube. Supply independent start points, so losing a limb cannot fool both.
import {bind,computeProgram} from '../src/gpu/programs.ts';
import {runProbe} from './verify-optics.js';

// Walk the beam against a datum reconstructed from three ordinates.
// Include columns crossing sea level and receivers on either side of a
// shell, from horizontal to vertical sunlight.
async function verifyColumns(gpu,input,output,read,assert,console) {
    const n=1024, r=6371000, data=new Float32Array(8*n);
    for(let i=0;i<n;i++) {
        const y=(i*1777)%8500, a=(i*137)%7000, b=(i*493)%7400;
        data.set([y,y+(i%19-9)*107,a,i%4 ? b : 0,
            i%13,(i%29-14)*41,(i%32)/31,y+[0,0.125,10,5000,10500,-1][i%6]],8*i);
    }
    const program=await computeProgram(gpu,'weather-probe',{entry:'columns'});
    const group=bind(gpu,program,null,null,null,null,null,null,input,output);
    gpu.device.queue.writeBuffer(input,0,data);
    const res=await runProbe(gpu.device,program,group,output,read,n*16,n/32);
    let outside=0, root=0, clamped=0, curved=0;
    for(let i=0;i<n;i++) {
        const [h,end,a,b,sag,surplus,cosine,target]=data.subarray(8*i,8*i+8);
        const mid=(a+b)/2+surplus;
        const lo=res[4*i], hi=res[4*i+1];
        for(let j=0;j<=64;j++) {
            const t=j/64;
            const datum=a*(1-t)*(1-2*t)+4*mid*t*(1-t)+b*t*(2*t-1);
            const y=h+(end-h-4*sag)*t+4*sag*t*t-Math.max(0,datum);
            if(datum<0) clamped++;
            if(y<Math.min(h-a,end-b)-1 || y>Math.max(h-a,end-b)+1) curved++;
            outside=Math.max(outside,lo-y,y-hi);
        }
        const axial=cosine*(r+h);
        const exact=target<=h ? 0 : Math.sqrt(axial*axial+(r+target)**2-(r+h)**2)-axial;
        root=Math.max(root,Math.abs(res[4*i+2]-exact));
    }
    console.log('Fitted columns',{n,clamped,curved,outside,root});
    assert.ok(clamped>100 && curved>1000 && outside<0.01 && root<0.125,'Column or solar intersection clipped');
}

export async function verifyPaths(gpu,renderer,input,output,read,assert,console) {
    const {device}=gpu, {bindings,passes}=renderer.fog;
    const {grain,repeat,world,directory}=bindings;
    await verifyColumns(gpu,input,output,read,assert,console);
    const support=await computeProgram(gpu,'weather-vt-test',{entry:'supports'});
    const tiles=bind(gpu,support,null,null,repeat,world,null,null,passes.referenceWorld,output);
    const n=96*96*6;
    const bounds=await runProbe(device,support,tiles,output,read,n*16,n/64);
    let worst=0, varied=0, narrowed=0;
    for(let i=0;i<bounds.length;i+=4) {
        worst=Math.max(worst,bounds[i],bounds[i+1]);
        if(bounds[i+2]<6400) narrowed++;
        if(bounds[i+3]>10) varied++;
    }
    console.log('Optical supports',{n,worst,varied,narrowed});
    assert.ok(worst<=8 && varied>1000 && narrowed>n/2,'Angular support clipped the source');
    const test=await computeProgram(gpu,'weather-probe',{entry:'paths'});
    const ref=await computeProgram(gpu,'weather-reference',{entry:'path_reference',constants:{stride:2}});
    const live=bind(gpu,test,renderer.uniform,grain,repeat,world,null,null,input,output,
        null,null,null,null,null,directory);
    const oracle=bind(gpu,ref,renderer.uniform,passes.grain,repeat,null,output,null,passes.referenceWorld,null,input);
    const r=6371000, samples=128, data=[], cases=[];
    const scaled=(n,s)=>n.map(x=>x*s);
    const radial=[38000,110000,600000,2400000,8000000,11600000,36000000,384400000,1e9];
    for (const h of radial) {
        cases.push('radial '+h);
        for (let j=0;j<samples;j++) {
            const y=(j+0.5)*2/samples-1, a=j*2.399963, b=Math.sqrt(1-y*y);
            const n=[b*Math.cos(a),y,b*Math.sin(a)];
            // A receiver beyond the planet must still see only the near bank.
            data.push(...scaled(n,r+h),h,...scaled(n,-1),h+2*r+1000,...scaled(n,r+9000),9000,
                0.006,0,2200,r+h);
        }
    }
    for (const kind of ['grazing','reverse','half','miss','mixed']) {
        cases.push(kind);
        for (let j=0;j<samples;j++) {
            const a=(j+0.31)*2*Math.PI/samples, d=kind==='reverse'?-1:1;
            const b=r+(kind==='miss'?12000:300);
            const x=b*Math.cos(a), y=b*Math.sin(a);
            const reach=kind==='half'?400000:800000;
            data.push(x,y,-d*400000,Math.hypot(b,400000)-r,0,0,d,reach,
                x,y,-d*400000,reach,0.00017,kind==='mixed'?0.00025:0,1800,0);
        }
    }
    const count=cases.length*samples;
    device.queue.writeBuffer(input,0,new Float32Array(data));
    const result=await runProbe(device,test,live,output,read,count*16,count/32);
    const truth=await runProbe(device,ref,oracle,output,read,count*4,count/32);
    let reverse=0, drift=0, raw=0, lost=0;
    for(let k=0;k<cases.length;k++) {
        const kind=cases[k];
        let mae=0, peak=0, wet=0;
        for(let j=0;j<samples;j++) {
            const i=k*samples+j, t=result[4*i], first=result[4*i+1], second=result[4*i+2];
            const err=Math.abs(t-truth[i]);
            mae+=err/samples;
            peak=Math.max(peak,err);
            if(truth[i]<0.99) wet++;
            if(kind==='grazing' || kind==='reverse') {
                assert.ok(first>100000 && second>100000,'Lost a grazing branch');
                if(kind==='reverse') reverse+=Math.abs(t-result[4*(i-samples)])/samples;
            } else if(kind==='half' || k<radial.length) {
                assert.ok(first>1000 && second===0,'Passed a solid or finite endpoint');
                if(k<radial.length) {
                    raw=Math.max(raw,Math.abs(t-result[j*4]));
                    drift=Math.max(drift,Math.abs(result[4*i+3]-result[j*4+3]));
                    assert.ok(Math.abs(result[4*i+3]-truth[i])<0.05,'Impact error '+kind+' ray '+j+': '+result[4*i+3]+' vs '+truth[i]);
                }
                else lost+=Math.abs(truth[i]-truth[i-2*samples])/samples;
            } else if(kind==='miss') assert.ok(t===1 && first+second===0,'Extinction in vacuum');
        }
        console.log('Optical path',{kind,wet,mae,peak});
        assert.ok(kind==='miss' || wet>12,'No attenuation in the reference set');
        assert.ok(mae<(k<radial.length?0.007:0.02) && peak<0.15,'Path differs from dense cube integral');
    }
    console.log('Optical path consistency',{drift,raw,reverse,lost});
    assert.ok(drift<0.00001 && raw<0.01 && reverse<0.01 && lost>0.025,'Vacuum, direction or missing branch error');
}
