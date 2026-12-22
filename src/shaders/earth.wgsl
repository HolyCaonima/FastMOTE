// The same registered grid drives the terrain, sea mask and climate.
// Longitude wraps at the date line. Latitude includes both polar caps.
@group(0) @binding(9) var earth_height : texture_2d<f32>;
@group(0) @binding(10) var earth_filter : sampler;

fn earth_uv(n: vec3f) -> vec2f {
    let angles = earth_angles(n);
    return vec2f(0.5) + angles/vec2f(6.28318530718,3.14159265359);
}
fn elevation_at(uv: vec2f) -> f32 {
    // Pixel centres at 89.95 S ... 89.95 N, with one extra polar
    // row on each side. Interpolate the last half cell to the pole.
    let y = uv.y*1800.0;
    let row = 1.0+y+min(0.0,y-0.5)+max(0.0,y-1799.5);
    return textureSampleLevel(earth_height,earth_filter,vec2f(uv.x,row/1802.0),0.0).r;
}
fn elevation(s: Spot) -> f32 { return elevation_at(earth_uv(metres(s))); }
