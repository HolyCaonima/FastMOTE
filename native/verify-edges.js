// A separate batch exercises zero-width intervals, signed starts and
// closures on a face. Solve radial optical depth independently in km.
import {resultLayout,Outcome,Trace} from '../src/gpu/optical.ts';

export async function verifyEdges(device,record,q,beam,output,read,view,site,up,haze,assert,console) {
    new Uint8Array(q.bytes).fill(0);
    const put=(i,o,d,a,b,mask)=>{
        q.set('origin',o,i);
        q.set('direction',d,i);
        q.set('start',a,i);
        q.set('end',b,i);
        q.set('tolerance',[0.0002,0.001],i);
        q.set('position_error',0.0001,i);
        q.set('flags',mask,i);
    };
    const point=site.map((x,k)=>x+0.5*up[k]);
    const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];
    const east=cross([0,-1,0],up);
    const axes=[up,east,cross(east,up)];
    for(const [j,d] of axes.entries()) {
        put(4*j,point,d,-4,4,Trace.smoke);
        put(4*j+1,point,d,-4,0,Trace.smoke);
        put(4*j+2,point,d,0,4,Trace.smoke);
        put(4*j+3,point,d.map(x=>-x),-4,4,Trace.smoke);
    }
    const down=up.map(x=>-x);
    const high=up.map(x=>x*120000);
    put(12,high,up,0,700000,Trace.air);
    put(13,high,down,0,150000,Trace.air);
    put(14,point,up,1,1,Trace.air|Trace.water);
    put(15,point,up,1,0,Trace.air);
    put(16,point,[0,0,0],0,1,Trace.water);
    put(17,point,up,0,2,Trace.water);
    q.set('width',0.25,17);
    q.set('slope',-0.2,17);
    put(18,high,down,0,150000,Trace.air);
    q.set('collision',0.05,18);
    q.set('position_error',0.25,18);
    put(19,point,up,0,80000,Trace.air|Trace.light);
    q.set('tolerance',[0,0],19);
    q.set('position_error',25000,19);
    device.queue.writeBuffer(beam,0,q.bytes);
    const e=device.createCommandEncoder();
    record(e);
    const bytes=20*resultLayout.size;
    e.copyBufferToBuffer(output,0,read,0,bytes);
    device.queue.submit([e.finish()]);
    await read.mapAsync(GPUMapMode.READ);
    const data=read.getMappedRange(0,bytes).slice(0);
    read.unmap();
    const floats=new Float32Array(data), flags=new Uint32Array(data);
    const value=(i,k,j=0)=>floats[(i*resultLayout.size+resultLayout.fields[k].offset)/4+j];
    const t=(i,j=0)=>value(i,'transmission',j);
    const state=i=>flags[(i*resultLayout.size+resultLayout.fields.status.offset)/4];
    let axisError=0;
    for(let i=0;i<12;i+=4) axisError=Math.max(axisError,Math.abs(t(i)-t(i+1)*t(i+2)),Math.abs(t(i)-t(i+3)));
    assert.ok(Math.min(t(0),t(4),t(8))<0.95 && axisError<0.0001,'Signed smoke segment');
    assert.ok(t(12)===1 && state(12)===0 && t(14)===1 && state(14)===0,'Non-empty vacuum path');
    for(const i of [15,16,17]) assert.equal(state(i),Outcome.invalid);
    const gas=[0.005802,0.013558,0.0331],ozone=[0.00065,0.001881,0.000085];
    let spectrum=0;
    for(let i=0;i<3;i++) {
        const depth=gas[i]*8*(1-Math.exp(-100/8))+0.003996*1.11*haze*1.2+ozone[i]*15;
        spectrum=Math.max(spectrum,Math.abs(t(13,i)-Math.exp(-depth)));
    }
    const seaError=Math.abs(value(13,'distance')-(120000+Math.hypot(...view.eye)-6371000));
    const collisionError=Math.abs(t(18,1)-Math.exp(-0.05));
    console.log('Transport boundaries',{axisError,spectrum,seaError,collisionError,states:[13,18,19].map(state)});
    assert.ok(state(13)&Outcome.solid);
    assert.ok(spectrum<0.0002 && seaError<0.1,'Sea or atmosphere clipping error');
    assert.ok((state(18)&Outcome.collision) && !(state(18)&Outcome.solid) &&
        value(18,'distance')<value(13,'distance') && collisionError<0.0002,'Collision after a surface');
    assert.ok(state(19)&Outcome.unresolved,'Lost an unresolved request');
}
