/** Only the coarse Earth seed is pinned. Pages are uploaded before the tag
 * that makes them visible. Returning to a still cached location costs no IO. */
import type { Gpu } from './device.ts';
import type { Vec3, View } from '../camera.ts';
import { earthGrid } from './earth.ts';
import { bind } from './programs.ts';
import { batch, count, edge, layers, missing, planTerrain, sea, slots, unpackPage } from './terrain-data.ts';

type Pages = (atlas: GPUTexture, orders: Uint32Array | null) => Uint32Array;
type Future = {eye: Vec3; ahead: Vec3};
const distance = (a: Vec3, b: Vec3) => Math.hypot(a[0]-b[0],a[1]-b[1],a[2]-b[2]);

// The optional web viewer reads the same shards via HTTP range requests.
// No whole-file fallback when a server ignores Range.
function webPages(device: GPUDevice): Pages {
    const base = import.meta.env.BASE_URL + 'terrain/';
    const index = fetch(base+'index.bin').then(async res=>{
        if (!res.ok) return null;
        const words = new Uint32Array(await res.arrayBuffer());
        return words.length===4+3*count && words[0]===0x32545646 && words[1]===count &&
            words[2]===edge && words[3]===512 ? words : null;
    }).catch(()=>null);
    let queue: number[] = [];
    const busy = new Set<number>();
    const ready = new Map<number,Uint8Array<ArrayBuffer> | number>();
    async function read(tile: number) {
        const entries = await index;
        if (!entries) return missing;
        const i = 4+tile*3, start = entries[i]!, size = entries[i+1]!;
        if (!size) return sea;
        if (size>3*edge*edge) return missing;
        const res = await fetch(base+'dem-'+Math.floor(tile/512)+'.bin',
            {headers:{Range:'bytes='+start+'-'+(start+size-1)}});
        if (res.status!==206) { await res.body?.cancel(); return missing; }
        return unpackPage(new Uint8Array(await res.arrayBuffer()),entries[i+2]!);
    }
    return (image,orders) => {
        if (orders) {
            queue = Array.from(orders);
            for (const tile of ready.keys()) if (!queue.some((key,i)=>!(i%2) && key===tile)) ready.delete(tile);
        }
        const result: number[] = [];
        for (let j=0;j<queue.length && result.length<2*batch;j+=2) {
            const tile=queue[j]!, slot=queue[j+1]!;
            if (tile<0 || busy.has(tile)) continue;
            const data=ready.get(tile);
            if (data===undefined) {
                if (busy.size>=6 || ready.size>=2*batch) continue;
                busy.add(tile);
                void read(tile).catch(()=>missing).then(data=>{
                    busy.delete(tile);
                    if (queue.some((k,i)=>!(i%2) && k===tile)) ready.set(tile,data);
                });
            } else {
                if (typeof data!=='number') {
                    device.queue.writeTexture({texture:image,origin:[(slot%4)*edge,((slot>>2)%4)*edge,slot>>4]},
                        data,{bytesPerRow:edge*2},[edge,edge,1]);
                }
                result.push(slot, (tile+1) | (typeof data==='number' ? data : 0));
                queue[j]=-1;
                ready.delete(tile);
            }
        }
        return new Uint32Array(result);
    };
}

async function load(gpu: Gpu) {
    const { device } = gpu;
    const earth = await earthGrid(gpu);
    const image = device.createTexture({
        label:'Terrain page cache',size:[4*edge,4*edge,layers],format:'rg8unorm',
        usage:GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST,
    });
    const tags = new Uint32Array(slots);
    const residency = {tags, hits:0, unavailable:0};
    const directory = device.createBuffer({label:'Terrain tags',size:tags.byteLength,
        usage:GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST});
    const transfer = (device as GPUDevice & {terrainPages?:Pages}).terrainPages ?? webPages(device);
    const atlas = image.createView({dimension:'2d-array'});
    function group(pipeline: GPUPipelineBase, ...inputs: (GPUBuffer | GPUBufferBinding | GPUTextureView | null)[]) {
        while (inputs.length < 9) inputs.push(null);
        return bind(gpu, pipeline, ...inputs, earth.terrain, earth.linear, atlas, directory);
    }
    let eye: Vec3 | undefined, direction: Vec3 | undefined;
    const stats = {wanted:0, pending:0, uploaded:0, replaced:0, failed:0, unavailable:0, requests:0, empty:0};
    function update(view: View, soon?: Future | null) {
        const ahead = soon?.ahead ?? view.ahead;
        const position = soon?.eye ?? view.eye;
        let orders: Uint32Array | null = null;
        if (!eye || !direction || distance(position,eye)>650 || distance(ahead,direction)>0.15) {
            const jobs = planTerrain(view,soon,residency);
            // An empty plan still cancels outstanding reads after a cut.
            if (jobs.length || stats.pending) {
                orders = new Uint32Array(2*jobs.length);
                let at = 0;
                for (const {tile,slot} of jobs) {
                    orders[at++] = tile;
                    orders[at++] = slot;
                }
            }
            stats.unavailable = residency.unavailable;
            stats.wanted = residency.hits + jobs.length;
            stats.pending = jobs.length;
            stats.requests += stats.pending;
            eye = [...position];
            direction = [...ahead];
        }
        if (!orders && !stats.pending) return;
        const ready = transfer(image,orders);
        for (let j=0;j<ready.length;j+=2) {
            const slot=ready[j]!, tag=ready[j+1]!;
            if (tags[slot]) stats.replaced++;
            tags[slot]=tag;
            if (tag&missing) { stats.failed++; stats.unavailable++; }
            else if (tag&sea) stats.empty++;
            else stats.uploaded++;
            stats.pending--;
        }
        if (ready.length) device.queue.writeBuffer(directory,0,tags);
    }
    return { group, directory, stats, update, bytes:earth.bytes + (4*edge)**2*layers*2 + tags.byteLength };
}

const cache = new WeakMap<GPUDevice, ReturnType<typeof load>>();
export function terrainGrid(gpu: Gpu) {
    let promise = cache.get(gpu.device);
    if (!promise) {
        promise = load(gpu);
        cache.set(gpu.device,promise);
    }
    return promise;
}
