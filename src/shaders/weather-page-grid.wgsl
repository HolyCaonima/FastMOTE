// The 4096 m roots of the medium forest continue upwards in powers of two.
// A column is keyed by its foot on the sea sphere. Each virtual brick has
// eight intervals and shares its ninth vertex with the next brick.
const PAGE_BASE = 4096.0;
const PAGE_RANKS = 4u;
const PAGE_SLOTS = 2048u;
const PAGE_EDGE = 288u;
const PAGE_DEPTH = 32u;
const PAGE_TAIL = 14u;
const PAGE_NONE = 65535u;
const PAGE_RADIUS = 6371000.0;

fn page_width(rank: u32) -> f32 { return PAGE_BASE * f32(1u << rank); }
fn page_slot(key: vec3i, rank: u32) -> u32 {
    let a = vec3u(key) & vec3u(7u);
    return 512u*rank + a.x + 8u*a.y + 64u*a.z;
}
// Fold the radial axis in half. Across the 8 cubed window, the absolute
// derivative of radius on the dominant axis stays above 0.50. Two centres
// four cells apart cannot both be within 0.867 cells of the sea sphere.
fn physical_page(key: vec3i, rank: u32) -> u32 {
    let n = abs(F.middle);
    let k = vec3u(key)&vec3u(7u);
    var a = k;
    if (n.x>=max(n.y,n.z)) { a=k.yzx; }
    else if (n.y>=n.z) { a=k.zxy; }
    return 256u*rank + a.x+8u*a.y+64u*(a.z&3u);
}
fn page_origin(slot: u32) -> vec3u {
    return vec3u(0u,0u,PAGE_TAIL) + 9u*vec3u(slot&31u, slot>>5u, 0u);
}
// The pinned angular mip has 6 x 6 tiles per face, 64 interior texels
// with a one-texel skirt. Four tiles across, four down per atlas plane.
fn tail_origin(tile: u32) -> vec3u {
    return vec3u(66u*(tile&3u),66u*((tile>>2u)&3u),tile>>4u);
}
fn page_focus() -> vec3f { return -normalize(F.middle)*PAGE_RADIUS; }

// The 216 pinned tiles occupy x=[0,264) in the first fourteen planes.
// Pack six faces of 96² certificates into eight unused 24 by 288 strips.
fn optical_tile(tile: vec3u) -> vec3u {
    let index = tile.x + 96u*(tile.y+96u*tile.z);
    return vec3u(264u+index%24u,(index/24u)%288u,index/(24u*288u));
}
