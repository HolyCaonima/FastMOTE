//! uses light air sky chart fog-grid weather-space weather-shadow weather-visibility weather-scatter weather-air weather-source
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

@group(0) @binding(12) var smoke : texture_3d<f32>;
@group(0) @binding(13) var opacity : texture_3d<f32>;
@group(0) @binding(14) var grain : texture_3d<f32>;
@group(0) @binding(15) var<uniform> charts : array<Chart, ON_HAND>;
@group(0) @binding(16) var depths : texture_depth_2d_array;
@group(0) @binding(17) var nearer : sampler_comparison;

fn particles(p: vec3f) -> f32 {
    let q = SMOKE_ORIGIN + (p - F.smoke_site) / SMOKE_SIZE;
    if (any(q < vec3f(0.0)) || any(q > vec3f(1.0))) { return 0.0; }
    let margin = min(q, 1.0-q);
    let state = textureSampleLevel(smoke, level_, q, 0.0);
    if (state.a <= 0.0001) { return 0.0; }
    let uv = (p - F.smoke_site) * 0.71 - state.xyz * 0.095 - vec3f(0.0, F.smoke_time*0.32, 0.0);
    let curl = textureSampleLevel(grain, repeat_, uv, 0.0);
    let warped = textureSampleLevel(smoke, level_, q + (curl.arg-0.5)*0.043, 0.0).a;
    let detail = textureSampleLevel(grain, repeat_, uv*2.67 + curl.gba*0.27, 0.0).r;
    let amount = mix(state.a, warped, 0.76) * smoothstep(0.04,0.68,0.63*curl.r + 0.37*detail);
    return 1.32 * F.plume * amount * smoothstep(0.0, 0.10, min(margin.x, min(margin.y, margin.z)));
}
// Intersect once per column. Integrate only the covered part of each slab.
fn smoke_span(dir: vec3f) -> vec2f {
    if (F.planet == 0u || F.plume <= 0.0) { return vec2f(1.0, 0.0); }
    let inv = 1.0 / select(dir, vec3f(1e-7), abs(dir) < vec3f(1e-7));
    let a = (F.smoke_site - SMOKE_ORIGIN * SMOKE_SIZE) * inv;
    let b = (F.smoke_site + (1.0 - SMOKE_ORIGIN) * SMOKE_SIZE) * inv;
    let lo = min(a,b);
    let hi = max(a,b);
    return vec2f(max(lo.x, max(lo.y, lo.z)), min(hi.x, min(hi.y, hi.z)));
}

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(prefix);
    if (any(id.xy >= size.xy)) { return; }
    let uv = (vec2f(id.xy) + 0.5) / vec2f(size.xy);
    let ray = ray_of(uv * vec2f(F.width, F.height));
    let L = incident(ray);
    let dir = weather_vector(ray);
    let span = smoke_span(dir);
    let len = length(ray);
    var light = vec3f(0.0);
    var left = 1.0;
    for (var i = 0u; i < size.z; i++) {
        var m = textureLoad(atlas, fog_tile(i) * size.xy + id.xy, 0);
        let a = fog_edge(i);
        let b = fog_edge(i + 1u);
        let start = max(a, span.x);
        let end = min(b, span.y);
        var z = 0.5 * (a+b);
        var soot = 0.0;
        if (end > start && left > 0.001) {
            let taps = u32(clamp(ceil((end-start)*len*13.0), 1.0, 48.0));
            let dt = (end-start)/f32(taps);
            var centre = 0.0;
            for (var j = 0u; j < taps; j++) {
                let s = start + (f32(j)+0.5)*dt;
                let d = particles(dir * s);
                soot += d;
                centre += d*s;
            }
            if (soot > 0.0001) {
                z = centre / soot;
                soot *= dt / (b-a);
                let p = weather_point(ray*z);
                let shadow = particles(dir*z + F.weather_sun*0.09) * 0.18
                           + particles(dir*z + F.weather_sun*0.31) * 0.26
                           + particles(dir*z + F.weather_sun*0.75) * 0.62;
                m = vec4f(m.x + soot, lit_fraction(ray*z,ray*(end-start)), water_tau(p,false)+shadow, water_tau(p,true));
            }
        }
        if (m.x > 0.0 && left > 0.001) {
            let tau = m.x * len * (b-a);
            let t = exp(-tau);
            let albedo = mix(vec3f(1.0), vec3f(0.48,0.455,0.435), saturate(soot/m.x));
            let source = scatter_light(L, m, weather_point(ray * z)) * albedo;
            light += left * (1.0 - t) * droplet(source, uv, z * 0.001 * length(ray));
            left *= t;
        }
        textureStore(prefix, vec3u(id.xy, i), vec4f(light, left));
    }
}
