//! uses light air sky sky-view chart fog-grid weather-space weather-shadow weather-visibility optical-phase optical-incident weather-lighting weather-scatter weather-air weather-source weather-page-grid weather-tree optical-segment optical-polynomial optical-puff optical-particle optical-soot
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
@group(0) @binding(18) var incident_light : texture_3d<f32>;
@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(prefix);
    if (any(id.xy >= size.xy)) { return; }
    let uv = (vec2f(id.xy) + 0.5) / vec2f(size.xy);
    let ray = ray_of(uv * vec2f(F.width, F.height));
    let L = incident(ray);
    let dir = weather_vector(ray);
    let len = length(ray);
    let window = smoke_window();
    var path = soot_path(vec3f(0.0),dir/len,vec2f(0.0,JOIN*len));
    let count = select(0u,4u*(size.z-NEAR_KNOTS),F.planet!=0u && F.plume>0.0);
    let step = window.y/max(1.0,f32(count)-1.0);
    var knot = 0u;
    var packed = vec4f(0.0);
    var depth = 0.0;
    let air_at = haze_address(uv,dir.y/len);
    var response = vec4f(0.0,0.0,0.0,1.0);
    for (var i = 0u; i < NEAR_KNOTS; i++) {
        var m = textureLoad(atlas, fog_tile(i) * size.xy + id.xy, 0);
        let a = fog_edge(i);
        let b = fog_edge(i + 1u);
        var z = 0.5 * (a+b);
        var soot = 0.0;
        if (count!=0u) {
            var part = vec2f(0.0);
            // A prefix stop does not imply another lighting evaluation.
            // Save the unitless depth of smoke alone, including empty gaps.
            while (knot<count) {
                let t = window.x+step*f32(knot);
                if (t>b) { break; }
                if (path.t<t*len && path.t<path.end) { part += advance_soot(&path,t*len); }
                packed[knot%4u] = depth+part.x;
                if (knot%4u==3u) { textureStore(prefix,vec3u(id.xy,NEAR_KNOTS+knot/4u),packed); }
                knot++;
            }
            if (path.t<b*len && path.t<path.end) { part += advance_soot(&path,b*len); }
            depth += part.x;
            if (part.x>0.0) {
                z = clamp(part.y/(len*part.x),a,b);
                soot = part.x/((b-a)*len);
                let p = weather_point(ray*z);
                let shadow = soot_chord(dir*z,F.weather_sun,SMOKE_SIZE*1.733).x;
                m = vec4f(m.x+soot,lit_fraction(ray*z,ray*(b-a)),water_tau(p,false)+shadow,water_tau(p,true));
            }
        }
        if (m.x > 0.0 && response.a > 0.001) {
            let tau = m.x * len * (b-a);
            if (soot==0.0) { z = mix(a,b,optical_centre(tau)); }
            var source = vec3f(0.0);
            let water = max(0.0,m.x-soot);
            if (water>0.0) {
                source = scatter_light(L,vec4f(water,m.yzw),weather_point(ray*z));
            }
            if (count!=0u) {
                let q = SMOKE_ORIGIN+(dir*z-F.smoke_site)/SMOKE_SIZE;
                let weight = incident_weight(incident_light,q);
                if (weight>0.0 || soot>0.0) {
                    let nu = clamp(dot(ray/len,F.sun),-1.0,1.0);
                    let direct = L.day.beam*(m.y*exp(-m.z));
                    let indirect = incident_mean(incident_light,level_,q);
                    source = mix(source,direct*L.phase.x+indirect,weight);
                    let smoke = CARBON_ALBEDO*(direct*hg(nu,F.smoke_g)+indirect);
                    source = mix(source,smoke,soot/m.x);
                }
            }
            response = add_segment(response,tau,droplet(source,uv,air_at,z*0.001*len));
        }
        textureStore(prefix, vec3u(id.xy, i), response);
    }
}
