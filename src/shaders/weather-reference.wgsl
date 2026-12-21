//! uses light weather-space weather-globe weather-local weather-density weather-hit
// WHY: an independent transmittance reference for the quality test. Follow the
// centre pixel in each 5 x 5 block, taking short, equal steps all the way to
// the real surface. No froxels, depth reduction, skip bounds or reprojection.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var surface : texture_depth_2d;
@group(0) @binding(4) var<storage, read_write> values : array<f32>;
@group(0) @binding(5) var climate : texture_2d<f32>;
@group(0) @binding(6) var world : texture_cube<f32>;
@group(0) @binding(7) var<storage, read> splat_hits : array<vec2u>;
override stride : f32 = 4.0;

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(surface) / 5u;
    if (any(id.xy >= size)) { return; }
    let pixel = id.xy * 5u + 2u;
    let ray = ray_of(vec2f(pixel) + 0.5);
    let unit_ray = normalize(ray);
    let depth = weather_depth(surface, pixel);
    let end = min(WEATHER_RANGE, length(ray) * F.near / max(depth, 1e-9));
    var tau = 0.0;
    for (var s = 0.0; s < end && tau < 12.0; s += stride) {
        let ds = min(end - s, stride);
        let d = s + 0.5 * ds;
        let p = weather_point(unit_ray * d);
        tau += ds * water(p, 0.0) * select(1.0 - smoothstep(0.74 * WEATHER_RANGE, WEATHER_RANGE, d), 1.0, F.planet != 0u);
    }
    values[id.y * size.x + id.x] = exp(-tau);
}
