// Earth-fixed octrees. Keep a moving window of possible addresses at each
// level. A link names the first of eight siblings, with x varying fastest.
// Only the middle 8 cubed of a window can open. Those children exactly fill
// the next window, even as the eye crosses a negative cell boundary.
const TREE_LEVELS = 15u;
const TREE_ROOT = PAGE_BASE;
const TREE_SIDE = 16u;
const TREE_FINE = 0u;
const CLOUD_BIT = 1u;
const MIST_BIT = 2u;
const SMOKE_BIT = 4u;
const NO_CHILD = 0xffffffffu;
const EVEN_WATER = 1u << 30u;
// Smoke scatters less of the light it removes than suspended water does.
fn smoke_share(water: f32, soot: f32) -> f32 {
    return 0.46*soot / max(1e-10,water + 0.46*soot);
}

struct MediumNode {
    child : u32,      // low 16 bits child base, high 16 bits column page, 65535 absent
    support : u32,    // component mask, then eight child masks (3 bits each)
    water : u32,      // mean cloud and mist extinction at the eight probes
    range_ : u32,     // min and max sampled extinction, never a proof of empty air
    soot : u32,       // mean smoke extinction and scattering asymmetry
    climate : u32,    // vapour and condensate
    motion : u32,     // velocity east and north
    vertical : u32,   // vertical velocity and temperature
}

// Optical sidecar indexed by the same key. The child model is the decoded
// parent plus a signed trilinear residual. Bounds refer to one refinement.
struct OpticalBounds {
    peak: vec2f,       // absolute residual by material, in inverse metres
    maximum: vec2f,    // maximum decoded child coefficients
    axis: vec4f,       // variation, transverse x and y, opposite faces
}

fn field_offset(level: u32) -> vec3u {
    return vec3u(0,0,(level-TREE_FINE)*32u);
}

fn tree_size(level: u32) -> f32 { return TREE_ROOT / f32(1u << level); }
// Subtract whole steps before returning to metres. The tree never drifts
// with the wind. Its contents do, through local_phase and the smoke solver.
fn tree_offset(s: f32) -> vec3f {
    let mask = vec3i(i32(s / F.unit) - 1);
    return vec3f(F.eye_at & mask) * F.unit + F.eye_rest;
}
fn tree_origin(level: u32, s: f32) -> vec3f {
    return vec3f(-8.0 * s) - tree_offset(select(2.0 * s, s, level == 0u));
}
fn tree_id(i: vec3u, level: u32) -> u32 {
    let family = (i.x >> 1u) + 8u * (i.y >> 1u) + 64u * (i.z >> 1u);
    return level * 4096u + 8u * family + (i.x & 1u) + 2u * (i.y & 1u) + 4u * (i.z & 1u);
}
fn tree_octant(i: u32) -> vec3u {
    return vec3u(i, i >> 1u, i >> 2u) & vec3u(1u);
}
fn tree_max(p: vec3f) -> f32 { return max(max(abs(p.x), abs(p.y)), abs(p.z)); }
