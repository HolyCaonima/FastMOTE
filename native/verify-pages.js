// Probe virtual addresses after a climate update, missing pages and camera cuts.
// Damage only a private copy of the mapping. Keep the live render graph intact.
import {CLOUD_VIEW} from '../src/world/flight.ts';
import {bind,computeProgram} from '../src/gpu/programs.ts';

export async function verifyPages(gpu,renderer,pose,draw,output,read,assert,console) {
    const {device} = gpu, fog = renderer.fog;
    const {world,grain,repeat,directory} = fog.bindings;
    const {tree,referenceWorld} = fog.passes;
    const e = () => device.createCommandEncoder();
    async function copy(encoder,src,bytes) {
        encoder.copyBufferToBuffer(src,0,read,0,bytes);
        device.queue.submit([encoder.finish()]);
        await read.mapAsync(GPUMapMode.READ);
        const data=read.getMappedRange(0,bytes).slice(0);
        read.unmap();
        return data;
    }
    async function keys() {
        const data = new Int32Array(await copy(e(),directory,directory.size));
        const ids = new Set();
        let dirty = 0;
        for (let i=0;i<data.length;i+=4) {
            const w=data[i+3];
            if (!w) continue;
            const id=(w&65535)-1;
            const slot=i/4, rank=slot>>9;
            assert.equal((data[i]&7)+8*(data[i+1]&7)+64*(data[i+2]&7),slot%512);
            assert.equal(id>>8,rank);
            assert.ok(!ids.has(id),'Two live pages share a physical brick');
            ids.add(id);
            dirty+=w>>>16;
        }
        assert.ok(ids.size>100 && ids.size<=1024,'Insufficient resident weather pages');
        return {data,dirty,live:ids.size,ids};
    }
    const test=await computeProgram(gpu,'weather-vt-test');
    const table=device.createBuffer({size:directory.size,usage:GPUBufferUsage.UNIFORM|GPUBufferUsage.COPY_DST});
    const group=bind(gpu,test,renderer.uniform,grain,repeat,world,table,fog.passes.grain,referenceWorld,output);
    const n=16384;
    async function compare(data,rank) {
        device.queue.writeBuffer(table,0,data);
        const encoder=e();
        const pass=encoder.beginComputePass();
        pass.setPipeline(test);
        pass.setBindGroup(0,group);
        pass.dispatchWorkgroups(n/64);
        pass.end();
        const results=new Float32Array(await copy(encoder,output,n*32));
        let noise=0,tail=0,pairs=0,band=0,climate=0;
        for(let i=0;i<results.length;i+=8) {
            noise=Math.max(noise,results[i]);
            tail=Math.max(tail,results[i+1]);
            assert.equal(results[i+2],rank);
            assert.equal(results[i+3],0);
            assert.equal(results[i+4],0);
            pairs+=results[i+5];
            band=Math.max(band,results[i+6]);
            climate=Math.max(climate,results[i+7]);
        }
        console.log('VT samples',{n,rank,noise,tail,pairs,band,climate});
        assert.ok(noise<0.005 && tail<0.005,'Page filtering differs from source');
        if (rank===0) assert.ok(pairs>4000 && climate<0.005 && band<0.1,'Page content mismatch');
        if (rank===4) assert.ok(band<0.00001,'Broken fallback for procedural field');
    }
    const home=()=>pose(CLOUD_VIEW,-0.02,0.16,1);
    home();
    await draw(2);
    const initial=await keys();
    assert.equal(initial.dirty,0);
    const nodes=new Uint32Array(await copy(e(),tree.nodes,tree.nodes.size));
    const field=tree.layout.fields.child.offset/4;
    let links=0;
    for(let i=field;i<nodes.length;i+=tree.layout.size/4) {
        const slot=nodes[i]>>>16;
        if(slot===65535) continue;
        assert.ok(initial.ids.has(slot),'Broken medium to VT link');
        links++;
    }
    assert.ok(links>60000);
    await compare(initial.data,0);
    const broken=initial.data.slice();
    // Retain a valid physical ID but change its signed virtual coordinate.
    for(let i=0;i<512*4;i+=4) broken[i]+=8;
    await compare(broken,1);
    broken.fill(0);
    await compare(broken,4);
    pose(CLOUD_VIEW,-0.02,0.16,6);
    await draw(1);
    const slide=await keys();
    assert.ok(slide.dirty>0 && slide.dirty<slide.live,'Window failed to reuse pages');
    pose(CLOUD_VIEW,-0.02,0.16,240);
    await draw(1);
    const cut=await keys();
    assert.equal(cut.dirty,cut.live);
    home();
    await draw(1);
    const back=await keys();
    assert.equal(back.dirty,back.live);
    assert.ok(back.data.every((v,i)=>i%4===3 ? (v&65535)===initial.data[i] : v===initial.data[i]));
    await compare(back.data,0);
    console.log('PASS VT residency',{live:initial.live,links,slide:slide.dirty,reused:slide.live-slide.dirty,cut:cut.dirty,bytes:tree.pages.bytes});
}
