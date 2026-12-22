/** Fixed physical slots. A tag identifies the virtual tile, even across
 * the date line. The high bits mean empty water or an unavailable source. */
import type { Vec3, View } from '../camera.ts';

export const edge = 244, layers = 36, slots = 564, count = 70329;
export const sea = 0x40000000, missing = 0x80000000;
export const batch = 16;
const degrees = 180 / Math.PI, radius = 6371000;
const wrap = (n: number, w: number) => (n % w + w) % w;
const clip = (x: number, bound: number) => Math.max(-bound, Math.min(x, bound));

// First ID, map width, first physical slot, window width and height,
// angular size in degrees and highest prefetch altitude in km.
const levels = [
    [0, 90, 0, 10, 10, 4, 5500],
    [4096, 360, 100, 15, 12, 1, 1800],
    [69120, 30, 280, 10, 10, 1/15, 110],
    [70020, 15, 380, 10, 10, 2/15, 185],
    [70245, 8, 480, 8, 8, 4/15, 280],
    [70309, 4, 544, 4, 4, 8/15, 420],
    [70325, 2, 560, 2, 2, 16/15, 680],
] as const;

export interface Request { tile: number; slot: number; priority: number }
type Residency = {tags: Uint32Array; hits: number; unavailable: number};

/** Keep the footprint around the eye. Offset by at most two tiles towards
 * the ground intercept. A shallow ray or an upcoming turn favours the horizon. */
export function planTerrain(view: View, soon?: { eye: Vec3; ahead: Vec3 } | null, cache?: Residency): Request[] {
    if (cache) cache.hits = cache.unavailable = 0;
    const [x,y,z] = view.eye;
    const r = Math.hypot(x,y,z), horizontal = Math.hypot(x,z);
    const alt = Math.max(0,r-radius);
    const lat = Math.atan2(y,horizontal)*degrees;
    const lon = Math.atan2(8*x-15*z,15*x+8*z)*degrees;
    const u = x/(horizontal || 1), v = z/(horizontal || 1), cos = Math.max(0.10,horizontal/r);
    const east = (p: Vec3) => v*p[0] - u*p[2];
    const south = (p: Vec3) => ((u*p[0]+v*p[2])*y - horizontal*p[1])/r;
    const d = soon?.ahead ?? view.ahead;
    const down = -(x*d[0]+y*d[1]+z*d[2])/r;
    const travel = alt / Math.max(0.025, down);
    const dx = soon ? east(soon.eye) - east(view.eye) : 0;
    const dy = soon ? south(soon.eye) - south(view.eye) : 0;
    const requests: Request[] = [];
    for (const [base, width, start, w, h, delta, ceiling] of levels) {
        if (alt > ceiling*1000) continue;
        const world = base < 69120;
        const px = (lon + (world ? 180 : -103))/delta;
        const py = ((world ? 90 : 37)-lat)/delta;
        const tileSize = radius*delta/degrees;
        const reach = Math.max(1.8,travel/tileSize);
        const leadX = clip((east(d)*reach + dx/tileSize)/cos, 2);
        const leadY = clip(south(d)*reach + dy/tileSize, 2);
        let left = Math.round(px + leadX - w/2), top = Math.round(py + leadY - h/2);
        if (!world) {
            if (px < -w || px > width+w || py < -h || py > width+h) continue;
            left = Math.max(0,Math.min(width-w,left));
            top = Math.max(0,Math.min(width-h,top));
        }
        for (let row=top; row<top+h; row++) for (let col=left; col<left+w; col++) {
            if (row < 0 || row >= (world ? width/2 : width)) continue;
            const i = world ? wrap(col,width) : col;
            const tile = base+row*width+i, slot = start+(row%h)*w+i%w;
            // A turn usually changes only a strip. Keep the other pages out
            // of the allocation and priority sort on the render thread.
            if (cache) {
                const tag = cache.tags[slot]!;
                if ((tag&0x3fffffff) === tile+1) {
                    cache.hits++;
                    if (tag&missing) cache.unavailable++;
                    continue;
                }
            }
            const ex = col+0.5-px, ey = row+0.5-py;
            const here = ex*ex + ey*ey;
            const ahead = (ex-leadX)**2 + (ey-leadY)**2;
            // The first ring at every resolution always beats a far page.
            const priority = 0.65*here + 0.35*Math.min(here, ahead);
            requests.push({tile, slot, priority});
        }
    }
    return requests.sort((a,b)=>a.priority-b.priority);
}

/** Reject incomplete, misplaced or corrupt data before exposing a mapping. */
export function unpackPage(src: Uint8Array, checksum: number): Uint8Array<ArrayBuffer> {
    const n = edge*edge;
    if (src.length<n || src.length>3*n) throw Error('Bad page size');
    let a=1, b=0;
    for (let i=0;i<src.length;i++) { a+=src[i]!; b+=a; }
    if ((((b%65521)<<16) | (a%65521))>>>0 !== checksum) throw Error('Bad page checksum');
    const dst = new Uint8Array(n*2);
    let at=n, last=0;
    for (let i=0;i<n;i++) {
        const delta = src[i]!<<24>>24;
        if (delta===-128) {
            last = src[at++]! | (src[at++]!<<8);
        } else last = (last+delta)&65535;
        dst[2*i]=last;
        dst[2*i+1]=last>>>8;
    }
    if (at!==src.length) throw Error('Bad page escapes');
    return dst;
}
