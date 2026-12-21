//! uses light air sky fog-grid weather-space weather-scatter weather-air weather-source
// WHY: retain a radiance and transmittance prefix for every slab. Geometry
// chooses its own endpoint without tracing another ray or borrowing a depth.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var atlas : texture_2d<f32>;
@group(0) @binding(2) var through : texture_2d<f32>;
@group(0) @binding(3) var many : texture_2d<f32>;
@group(0) @binding(4) var whole : texture_2d_array<f32>;
@group(0) @binding(5) var level_ : sampler;
@group(0) @binding(6) var prefix : texture_storage_3d<rgba16float, write>;
@group(0) @binding(7) var shafts : texture_3d<f32>;
@group(0) @binding(8) var added : texture_3d<f32>;
@group(0) @binding(9) var left_ : texture_3d<f32>;
@group(0) @binding(10) var transport : texture_3d<f32>;
@group(0) @binding(11) var repeat_ : sampler;

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(prefix);
    if (any(id.xy >= size.xy)) { return; }
    let uv = (vec2f(id.xy) + 0.5) / vec2f(size.xy);
    let ray = ray_of(uv * vec2f(F.width, F.height));
    let L = incident(ray);
    var light = vec3f(0.0);
    var left = 1.0;
    for (var i = 0u; i < size.z; i++) {
        let m = textureLoad(atlas, fog_tile(i) * size.xy + id.xy, 0);
        if (m.x > 0.0 && left > 0.001) {
            let tau = m.x * length(ray) * (fog_edge(i + 1u) - fog_edge(i));
            let t = exp(-tau);
            let z = (fog_edge(i) + fog_edge(i + 1u)) * 0.5;
            let source = scatter_light(L, m, weather_point(ray * z));
            light += left * (1.0 - t) * droplet(source, uv, z * 0.001 * length(ray));
            left *= t;
        }
        textureStore(prefix, vec3u(id.xy, i), vec4f(light, left));
    }
}
