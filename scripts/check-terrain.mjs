// Exercise the actual view scheduler, cross every populated page boundary,
// and decode independent source readings. No native window or online service.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {edge, count, slots, layers, missing, sea, planTerrain, unpackPage} from '../src/gpu/terrain-data.ts';

function view(lon,lat,alt,turn) {
    const a=Math.atan2(8,15)-lon*Math.PI/180, b=lat*Math.PI/180;
    const eye=[Math.cos(a)*Math.cos(b),Math.sin(b),Math.sin(a)*Math.cos(b)].map(v=>v*(6371000+alt));
    const ahead=[Math.sin(a)*turn,0,-Math.cos(a)*turn];
    return {eye,ahead};
}
const here = view(104.03624,36.03989,1555,1);
const east = planTerrain(here);
const west = planTerrain(view(104.03624,36.03989,1555,-1));
const ids = list=>new Set(list.map(x=>x.tile));
const first=ids(east), second=ids(west);
assert.equal(east.length,slots);
assert.ok(east.filter(x=>!second.has(x.tile)).length>50);
const centre = 69120+14*30+15;
assert.ok(first.has(centre) && second.has(centre));
assert.ok(east.findIndex(x=>x.tile===centre)<16);
assert.deepEqual(planTerrain(here),east);
// Filtering before the sort must leave the same priorities and tie order
// as filtering the full plan afterwards, including fallback and sea tags.
const cache = {tags:new Uint32Array(slots), hits:0, unavailable:0};
for (const {tile,slot} of east) cache.tags[slot] = (tile+1) | (slot%7===0 ? missing : slot%5===0 ? sea : 0);
assert.deepEqual(planTerrain(here,null,cache),[]);
assert.equal(cache.hits,slots);
assert.equal(cache.unavailable,Math.ceil(slots/7));
const turn = planTerrain(here,{eye:here.eye,ahead:view(104.03624,36.03989,1555,-1).ahead},cache);
assert.deepEqual(turn,west.filter(x=>!first.has(x.tile)));
assert.equal(cache.hits,west.length-turn.length);
assert.equal(cache.unavailable,west.filter(x=>first.has(x.tile) && x.slot%7===0).length);
assert.equal(planTerrain(view(104,36,11600000,1)).length,0);
assert.ok(planTerrain(view(104,36,300000,1)).every(x=>x.tile<69120 || x.tile>=70309));
for (const x of [-179.99,-143,0,87,103,104,105,179.99]) for (const y of [-89,-10,28,35,36,37,89]) {
    const list=planTerrain(view(x,y,8000,-1));
    assert.equal(new Set(list.map(r=>r.slot)).size,list.length);
    assert.equal(ids(list).size,list.length);
    assert.ok(list.every(r=>r.slot>=0 && r.slot<slots && r.tile>=0 && r.tile<count));
}
const seam = ids(planTerrain(view(179.999,0,8000,1)));
assert.ok(seam.has(4096+90*360+359) && seam.has(4096+90*360));
console.log('PASS camera position, heading, altitude, date line and unique slots',
    {slots,cacheBytes:(4*edge)**2*layers*2+slots*4});
if (process.argv.includes('--plan')) process.exit(0);

const file = name=>readFileSync(new URL('../public/terrain/'+name, import.meta.url));
const index = file('index.bin');
assert.equal(index.length,16+12*count);
assert.equal(index.toString('ascii',0,4),'FVT2');
assert.deepEqual([4,8,12].map(i=>index.readUInt32LE(i)),[count,edge,512]);
let shard=-1, bytes, tested=false, occupied=0, joins=0;
function page(tile) {
    const at=16+12*tile, offset=index.readUInt32LE(at), length=index.readUInt32LE(at+4);
    if (!length) return null;
    if (tile>>9!==shard) {
        shard=tile>>9;
        bytes=file('dem-'+shard+'.bin');
    }
    const checksum=index.readUInt32LE(at+8);
    const src=bytes.subarray(offset,offset+length);
    assert.equal(src.length,length);
    if (!tested) {
        const corrupt=src.slice().map((x,k)=>k===40?x^1:x);
        assert.throws(()=>unpackPage(corrupt,checksum),/checksum/);
        assert.throws(()=>unpackPage(src.subarray(0,32),checksum),/size/);
        tested=true;
    }
    return new Uint16Array(unpackPage(src,checksum).buffer);
}
function join(a,b,dx) {
    if (!a || !b) return;
    const di=dx?1:edge, dj=dx?edge:1;
    for (let j=0;j<edge;j++) for(let i=0;i<4;i++){
        const k=i*di+j*dj;
        assert.equal(a[k+240*di],b[k]);
    }
    joins++;
}
const grids=[[0,90,45],[4096,360,180],[69120,30,30],[70020,15,15],[70245,8,8],[70309,4,4],[70325,2,2]];
for(const [start,w,h] of grids) {
    const above=Array(w);
    for(let y=0;y<h;y++) {
        for(let x=0;x<w;x++) {
            const p=page(start+y*w+x);
            if(p) occupied++;
            if(start>=69120) assert.ok(p);
            if(x>0) join(above[x-1],p,true);
            join(above[x],p,false);
            above[x]=p;
        }
        if(start<69120) join(above[w-1],above[0],true);
    }
}
function globalSample(lon,lat,fine) {
    const n=fine?240:60, x=(lon+180)*n, y=(90-lat)*n;
    const p=page((fine?4096:0)+Math.floor(y/240)*(fine?360:90)+Math.floor(x/240));
    const start=(y%240+1)*edge+x%240+1;
    return [0,1,edge,edge+1].reduce((s,k)=>s+p[start+k]-32768,0)/8;
}
for (const [lon,lat,h] of [[104,36,1736],[-121,38,46.5],[85,32.5,5047],[87,28,5368.75],
    [116,41,1206.5],[15,25,552.25],[-112,36,2181.75],[2,47,137.25],[6,46,471.25]])
    assert.equal(globalSample(lon,lat,true),h);
for (const [lon,lat,h] of [[-60,-5,48.25],[15,25,554.75],[85,32.5,5068],[87,28,5453.75],[104,36,1712.75]])
    assert.equal(globalSample(lon,lat,false),h);
for (let k=2;k<6;k++) {
    const [a,w]=grids[k], [b,n]=grids[k+1];
    const p=page(a+w+1), q=page(b);
    for(let y=0;y<120;y+=7) for (let x=0;x<120;x+=3) {
        const i=(2+2*y)*edge+2+2*x;
        const mean=(p[i]+p[i+1]+p[i+edge]+p[i+edge+1])/4;
        assert.ok(Math.abs(mean-q[(122+y)*edge+122+x])<=1);
    }
}
console.log('PASS terrain files, boundaries, both global spacings and regional averages',{occupied,joins});
