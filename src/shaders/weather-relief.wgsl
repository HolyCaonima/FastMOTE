//! uses field forest stones march
// Read the very same streaming SDF as the walker's foot probes. A few
// bounded Newton steps find a height near the dominant surface. The weather
// field deliberately smooths overhangs. The splat depth still clips them.
const TALLEST = 0.0;
const PATIENCE = 32u;
fn exact(leaf: Leaf, p: vec3f) -> vec4f { return coarse(leaf, p); }
@group(0) @binding(3) var heights : texture_storage_2d<rgba16float, write>;

fn floor_height(xz: vec2f, guess: f32) -> f32 {
    let up = normalize(-F.middle);
    let local = F.weather_east * xz.x + F.weather_north * xz.y;
    let sag = dot(xz, xz) / (2.0 * RADIUS);
    var h = guess;
    for (var k = 0; k < 6; k++) {
        let p = local + up * (h - F.fog_origin.y - sag);
        let leaf = leaf_at(p);
        if (leaf.edge == 0.0) { break; }
        let a = coarse(leaf, p);
        let step_ = a.w * (leaf.edge / 16.0) / clamp(dot(up, a.xyz), 0.6, 1.8);
        h = clamp(h - step_, -2000.0, 10500.0);
        if (abs(step_) < 0.35) { break; }
    }
    return h;
}
@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let uv = (vec2f(id.xy) + 0.5) / vec2f(textureDimensions(heights)) - 0.5;
    let outer = floor_height(uv * 24576.0, 1200.0);
    let inner = floor_height(uv * 1024.0, outer);
    var ground = 0.0;
    if (F.plume > 0.0) {
        let h = F.fog_origin.y + F.smoke_site.y;
        ground = floor_height(F.smoke_site.xz + uv*8.0, h) - h;
    }
    textureStore(heights, id.xy, vec4f(outer, inner, ground, 0.0));
}
