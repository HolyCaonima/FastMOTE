// WHY: the near frustum is rasterised into 8 x 6 tiles and integrated once per
// column. The far field continues at the same boundary, with coarser depth knots.
const ACROSS = 8u;
const ROWS = 6u;
const JOIN = 1536.0;
const FAR_KNOTS = 16u;
const EVEN_KNOTS = 8.0;
const METRES = 225.0;
const BEND = 370.0;
fn fog_tile(i: u32) -> vec2u { return vec2u(i % ACROSS, i / ACROSS); }
fn fog_edge(i: u32) -> f32 { return JOIN * f32(i * i) / f32(ACROSS * ROWS * ACROSS * ROWS); }
// Most mountains piercing the cloud deck are in the first few kilometres.
// Keep even spacing there before opening the remaining knots to the horizon.
fn far_edge(i: u32) -> f32 {
    let tail = max(0.0, f32(i) - EVEN_KNOTS);
    return JOIN + METRES * f32(i) + BEND * tail * tail;
}
fn far_index(z: f32) -> f32 {
    let d = max(0.0, z - JOIN);
    let x = max(0.0, d - EVEN_KNOTS * METRES);
    return min(d / METRES, EVEN_KNOTS) + 2.0 * x / (METRES + sqrt(METRES * METRES + 4.0 * BEND * x));
}
