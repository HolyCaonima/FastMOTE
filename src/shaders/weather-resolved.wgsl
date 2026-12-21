//! uses light fog-grid weather-space weather-air fog-view weather-hit
// Sample the displayed local integral at the same pixel centres and opaque
// depths as weather-reference. No atmospheric colour or display AA.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var surface : texture_depth_2d;
@group(0) @binding(2) var fog : texture_3d<f32>;
@group(0) @binding(3) var distant : texture_3d<f32>;
@group(0) @binding(4) var shafts : texture_3d<f32>;
@group(0) @binding(5) var level_ : sampler;
@group(0) @binding(6) var<storage, read_write> values : array<f32>;
@group(0) @binding(7) var<storage, read> splat_hits : array<vec2u>;

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(surface) / 5u;
    if (any(id.xy >= size)) { return; }
    let pixel = id.xy * 5u + 2u;
    let z = F.near / max(weather_depth(surface,pixel),1e-9);
    values[id.y * size.x + id.x] = weather_result(vec3f(0.0), vec2f(pixel)+0.5, z).a;
}
