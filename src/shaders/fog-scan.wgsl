//! uses light air sky sky-view chart fog-grid weather-space weather-shadow weather-visibility weather-scatter weather-air weather-source weather-page-grid weather-tree weather-find optical-segment optical-polynomial optical-soot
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

@group(0) @binding(12) var soot_field : texture_3d<f32>;
@group(0) @binding(13) var opacity : texture_3d<f32>;
@group(0) @binding(14) var<storage,read> soot_blocks : array<u32>;
@group(0) @binding(15) var<uniform> charts : array<Chart, ON_HAND>;
@group(0) @binding(16) var depths : texture_depth_2d_array;
@group(0) @binding(17) var nearer : sampler_comparison;
@group(0) @binding(18) var<storage, read> weather_nodes : array<MediumNode>;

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
    let air_at = haze_address(uv,dir.y/len);
    var response = vec4f(0.0,0.0,0.0,1.0);
    for (var i = 0u; i < size.z; i++) {
        var m = textureLoad(atlas, fog_tile(i) * size.xy + id.xy, 0);
        let a = fog_edge(i);
        let b = fog_edge(i + 1u);
        let start = max(a, span.x);
        let end = min(b, span.y);
        var z = 0.5 * (a+b);
        var soot = 0.0;
        if (end>start && response.a>0.001) {
            // A tree miss rejects the entire chord only inside one tested
            // octant. The plume texture has its own sub-cell occupancy.
            let mid = ray*(0.5*(start+end));
            let half = abs(ray)*(0.5*(end-start));
            let h = tree_size(9u)*0.5;
            let at = mid+tree_offset(h);
            let one = all(floor((at-half)/h)==floor((at+half)/h));
            if (!one || (tree_find(mid,7u,9u).y & SMOKE_BIT)!=0u) {
                let path = soot_chord(dir*start,dir/len,(end-start)*len);
                if (path.x>0.0) {
                    z = start+path.y/(len*path.x);
                    soot = path.x/((b-a)*len);
                    let p = weather_point(ray*z);
                    let shadow = soot_chord(dir*z,F.weather_sun,SMOKE_SIZE*1.733).x;
                    m = vec4f(m.x+soot,lit_fraction(ray*z,ray*(end-start)),water_tau(p,false)+shadow,water_tau(p,true));
                }
            }
        }
        if (m.x > 0.0 && response.a > 0.001) {
            let tau = m.x * len * (b-a);
            if (soot==0.0) { z = mix(a,b,optical_centre(tau)); }
            let albedo = mix(vec3f(1.0), vec3f(0.48,0.455,0.435), saturate(soot/m.x));
            var lighting = L;
            if (soot > 0.0) {
                let nu = clamp(dot(ray/len,F.sun),-1.0,1.0);
                lighting.phase.x = mix(L.phase.x,hg(nu,F.smoke_g),smoke_share(max(0.0,m.x-soot),soot));
            }
            let source = scatter_light(lighting, m, weather_point(ray * z)) * albedo;
            response = add_segment(response,tau,droplet(source,uv,air_at,z*0.001*len));
        }
        textureStore(prefix, vec3u(id.xy, i), response);
    }
}
