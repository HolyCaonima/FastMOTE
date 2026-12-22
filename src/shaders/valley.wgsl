//! uses field light chart air sky sky-view tone fog-grid weather-space weather-shadow weather-air fog-view
// WHY: a raster terrain with real depth and a single fixed sun chart. Both droplets and
// ground see this shadow. The atmosphere, lens and fog lookup are the planet's own.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var<storage, read> terrain : array<vec4f>;
@group(0) @binding(2) var<uniform> chart : Chart;
@group(0) @binding(3) var depths : texture_depth_2d_array;
@group(0) @binding(4) var nearer : sampler_comparison;
@group(0) @binding(5) var through : texture_2d<f32>;
@group(0) @binding(6) var many : texture_2d<f32>;
@group(0) @binding(7) var whole : texture_2d_array<f32>;
@group(0) @binding(8) var level_ : sampler;
@group(0) @binding(9) var added : texture_3d<f32>;
@group(0) @binding(10) var left_ : texture_3d<f32>;
@group(0) @binding(11) var fog : texture_3d<f32>;
@group(0) @binding(12) var distant : texture_3d<f32>;
@group(0) @binding(13) var opacity : texture_3d<f32>;
@group(0) @binding(14) var repeat_ : sampler;
@group(0) @binding(15) var background : texture_2d<f32>;
@group(0) @binding(16) var surface : texture_depth_2d;
@group(0) @binding(17) var shafts : texture_3d<f32>;

struct Ground {
    @builtin(position) clip : vec4f,
    @location(0) pos : vec4f,
    @location(1) normal : vec3f,
}

fn vertex_id(v: u32, row: u32) -> u32 {
    let side = u32(round(sqrt(f32(arrayLength(&terrain)))));
    return (row + (v & 1u)) * side + v / 2u;
}

@vertex
fn shadow(@builtin(vertex_index) v: u32, @builtin(instance_index) row: u32) -> @builtin(position) vec4f {
    let p = on_chart(chart, terrain[vertex_id(v, row)].xyz - F.eye_rest);
    return vec4f(p.xy * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0), p.z, 1.0);
}

@vertex
fn project(@builtin(vertex_index) v: u32, @builtin(instance_index) row: u32) -> Ground {
    let id = vertex_id(v, row);
    let p = terrain[id];
    let side = u32(round(sqrt(f32(arrayLength(&terrain)))));
    let x = id % side;
    let y = id / side;
    let dx = terrain[id + min(side - x - 1u, 1u)].xyz - terrain[id - min(x, 1u)].xyz;
    let dz = terrain[id + min(side - y - 1u, 1u) * side].xyz - terrain[id - min(y, 1u) * side].xyz;
    let rel = p.xyz - F.eye_rest;
    let xy = vec2f(dot(F.right, rel), dot(F.up, rel)) * (2.0 * F.focal) / vec2f(F.width, F.height);
    let w = dot(F.ahead, rel);
    let shift = F.shift * vec2f(2.0, -2.0) / vec2f(F.width, F.height);
    return Ground(vec4f(xy + shift * w, F.near, w), p, normalize(cross(dz, dx)));
}

// Project a ray from the mirrored eye into the main depth buffer. The alpha
// channel distinguishes water from a real hit. Use the existing integrated
// fog along the hit ray, so reflected clouds are attenuated just once.
fn river_colour(at: vec2f, z: f32, fallback: vec3f) -> vec3f {
    let start = ray_of(at) * z;
    let p = (F.eye_rest + start).xz;
    let q = vec3f(p * vec2f(0.46, 1.75), F.weather_time * 0.27);
    let wave = noise(vec3i(floor(q)), fract(q), 97u);
    let rough = 0.002 + 0.017 / (1.0 + 0.006 * z);
    let normal = normalize(vec3f(0.2 * rough * sin(p.x * 2.1 + wave), 1.0, wave * rough));
    let view = normalize(start);
    let bounce = reflect(view, normal);
    let size = vec2f(F.width, F.height);
    var uv = at;
    var depth = 0.0;
    var lo = 0.0;
    var hi = 1.0;
    // Search in projected distance, then refine the first crossing.
    var hit = false;
    for (var i = 1; i <= 12; i++) {
        let s = select(min(0.9999, f32(i) * 0.125), 0.5 * (lo + hi), hit);
        let point = start * (1.0 - s) + bounce * (s * z);
        let w = dot(point, F.ahead);
        if (w < 0.01) { return fallback; }
        uv = axis_of(F) + vec2f(dot(F.right, point), -dot(F.up, point)) * F.focal / w;
        // A reflected sky ray can end just beyond the top of the viewport.
        // Extend the last sky colour there, then fade out over an angular
        // interval. A hard miss leaves a horizontal seam across the water.
        let clamped_uv = clamp(uv, vec2f(0.5), size - 0.5);
        if (any(uv != clamped_uv)) {
            depth = textureLoad(surface, vec2u(clamped_uv), 0);
            break;
        }
        depth = textureLoad(surface, vec2u(uv), 0);
        if (w * depth > (1.0 - s) * F.near) {
            hit = true;
            hi = s;
        } else {
            lo = s;
            if (!hit && i >= 8) { break; }
        }
    }
    let edge = min(uv, size - uv);
    let border = min(edge.x, edge.y) / F.height;
    let sky = depth == 0.0;
    let weight = select(smoothstep(0.0, 0.085, border), smoothstep(-0.32, 0.055, border), sky);
    if (weight <= 0.0) { return fallback; }
    let tap = clamp(uv, vec2f(0.5), size - 0.5);
    let sample_ = textureSampleLevel(background, level_, tap / size, 0.0);
    let reflection = in_fog(sample_.rgb, tap, F.near / max(depth, 1e-9));
    let fresnel = 0.04 + 0.96 * pow(1.0 - saturate(-dot(view, normal)), 5.0);
    return mix(fallback, reflection * vec3f(0.81, 0.91, 0.96), sample_.a * weight * sqrt(fresnel) * 0.82);
}

fn compose(at: vec2f) -> vec3f {
    let light = textureLoad(background, vec2u(at), 0);
    let z = F.near / max(textureLoad(surface, vec2u(at), 0), 1e-9);
    let result = weather_result(light.rgb, at, z);
    if (F.weather_debug != 0u && weather_on()) { return result.rgb; }
    if (light.a < 0.5 && result.a > 0.005) {
        return mix(result.rgb, river_colour(at, z, result.rgb), result.a);
    }
    return result.rgb;
}

@fragment
fn integrate(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let depth = textureLoad(surface, vec2u(pixel.xy), 0);
    return vec4f(compose(pixel.xy), F.deep * depth / F.near);
}

@fragment
fn display(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let at = pixel.xy;
    let combined = compose(at);
    if (F.weather_debug == 1u && weather_on()) { return vec4f(combined, 1.0); }
    let dither = (unit(hash2(u32(at.x), u32(at.y))) - 0.5) / 255.0;
    return vec4f(shown(combined) + dither, 1.0);
}

@fragment
fn ground(p: Ground) -> @location(0) vec4f {
    let rel = p.pos.xyz - F.eye_rest;
    let view = normalize(rel);
    let water = p.pos.w < 25.0;
    let q = p.pos.xyz / 19.0;
    let mottling = noise(vec3i(floor(q)), fract(q), 173u);
    let ripple = select(q * 6.0, q * vec3f(12.0, 1.0, 30.0), water);
    let grain = noise(vec3i(floor(ripple)), fract(ripple), 174u) * (1.0 - smoothstep(840.0, 3200.0, length(rel)));
    let detail = mottling + 0.55 * grain;
    let n = normalize(p.normal + vec3f(grain, 0.0, mottling) * select(0.29, 0.042, water));
    let rock = vec3f(0.27, 0.235, 0.21);
    let meadow = vec3f(0.085, 0.107, 0.067);
    let snow = smoothstep(1200.0, 1780.0, p.pos.y + (n.y - 0.7) * 390.0 + detail * 110.0);
    let green = smoothstep(0.58, 0.88, n.y + detail * 0.17) * (1.0 - smoothstep(310.0, 840.0, p.pos.y));
    var albedo = mix(mix(rock, meadow, green), vec3f(0.84, 0.87, 0.93), snow) * (1.0 + detail * 0.49);
    // The comparison covers both texels beside the receiver. Lift the point by
    // one texel along the geometric normal, or the lake shadows itself in stripes.
    let c = on_chart(chart, rel + p.normal * chart.texel * 1.35);
    var visible = 1.0;
    if ((F.flags & NO_SHADOWS) == 0u && all(c.xy > vec2f(0.0)) && all(c.xy < vec2f(1.0))) {
        visible -= textureSampleCompareLevel(depths, nearer, c.xy, 0, c.z + 0.00018);
    }
    let sun = SUN_POWER * sun_through(p.pos.y * 0.001, F.sun.y) * visible * weather_shadow(rel);
    let at = inset(vec2f((F.sun.y + 0.3) / 1.3, sqrt(p.pos.y * 0.001 / AIR)), vec2f(128.0, 16.0));
    let sky_light = textureSampleLevel(whole, level_, at, 0, 0.0).rgb + NIGHT
                  + textureSampleLevel(whole, level_, at, 1, 0.0).rgb * 0.58;
    var light = albedo * (sun * max(dot(n, F.sun), 0.0) / PI + sky_light * (0.48 + 0.52 * n.y));
    if (water) {
        let fresnel = pow(1.0 - clamp(-dot(view, n), 0.0, 1.0), 4.0);
        let glint = pow(max(0.0, dot(reflect(view, n), F.sun)), 520.0);
        light = mix(vec3f(0.02, 0.065, 0.073) * (sun * 0.16 + sky_light), 0.7 * sky_light, fresnel) + glint * sun;
    }
    light = through_haze(light, p.clip.xy / vec2f(F.width, F.height), length(rel) * 0.001);
    return vec4f(light, select(1.0, 0.0, water));
}

@vertex
fn far_corner(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(vec2f(f32((i << 1u) & 2u), f32(i & 2u)) * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn sky_colour(@builtin(position) at: vec4f) -> @location(0) vec4f {
    return vec4f(open_sky(normalize(ray_of(at.xy)),at.xy), 1.0);
}
