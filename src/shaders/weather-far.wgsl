//! uses light chart air sky fog-grid weather-space weather-globe weather-horizon weather-local weather-density weather-shadow weather-contact weather-visibility weather-scatter weather-air weather-source
// WHY: beyond the raster grid, skip clear intervals analytically. Keep depth
// knots so a hill, the sky and a camera inside the cloud can share a column.
// Temporal reconstruction follows the moving water, independently of terrain.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var<uniform> charts : array<Chart, ON_HAND>;
@group(0) @binding(4) var depths : texture_depth_2d_array;
@group(0) @binding(5) var nearer : sampler_comparison;
@group(0) @binding(6) var opacity : texture_3d<f32>;
@group(0) @binding(7) var through : texture_2d<f32>;
@group(0) @binding(8) var many : texture_2d<f32>;
@group(0) @binding(9) var whole : texture_2d_array<f32>;
@group(0) @binding(10) var level_ : sampler;
@group(0) @binding(11) var added : texture_3d<f32>;
@group(0) @binding(12) var left_ : texture_3d<f32>;
@group(0) @binding(13) var near_field : texture_3d<f32>;
@group(0) @binding(14) var last : texture_3d<f32>;
@group(0) @binding(15) var result : texture_storage_3d<rgba16float, write>;
@group(0) @binding(16) var stops : texture_2d<f32>;
@group(0) @binding(17) var shafts : texture_3d<f32>;
@group(0) @binding(18) var climate : texture_2d<f32>;
@group(0) @binding(20) var world : texture_cube<f32>;
@group(0) @binding(19) var transport : texture_3d<f32>;

// Extend by one column on each side for bilinear reconstruction. Keep the full
// last knot, even when the surface lies only just beyond the previous one.
fn beyond(id: vec2u, size: vec2u) -> f32 {
    var z = 0.0;
    for (var k = 0; k < 9; k++) {
        let c = clamp(vec2i(id) + vec2i(k % 3, k / 3) - 1, vec2i(0), vec2i(size) - 1);
        z = max(z, textureLoad(stops, c, 0).r);
    }
    let layer = far_index(min(z, WEATHER_RANGE));
    return far_edge(u32(ceil(layer)));
}

fn bank_range(beam: vec3f, cloud: bool, limit: f32) -> vec2f {
    if (weather_rate(cloud) == 0.0) { return vec2f(limit, limit); }
    let layer = weather_span(cloud);
    // Bound the curved surface by the extreme sagitta over this ray.
    let sag = dot(beam.xz, beam.xz) * limit * limit / 12742000.0;
    let rise = vec2f(layer.x - sag, layer.x + layer.y) - F.fog_origin.y;
    let span = rise / select(beam.y, 1e-6, abs(beam.y) < 1e-6);
    return clamp(vec2f(min(span.x, span.y), max(span.x, span.y)), vec2f(JOIN), vec2f(limit));
}

fn reproject(ray: vec3f, depth: f32, edge: f32, sample_: vec4f, count: f32, at_surface: bool) -> vec4f {
    if (F.history <= 0.0 || sample_.a > 0.9999) { return sample_; }
    let up = normalize(-F.middle);
    let height = F.fog_origin.y + dot(ray, up) * depth;
    let cloud = smoothstep(F.fog_top - 0.25 * F.fog_depth, F.fog_top, height);
    let rise = mix(F.deck_motion.x, F.deck_motion.y, cloud);
    let old = ray * depth + F.weather_motion - up * rise;
    let z = dot(F.old_ahead, old);
    if (z < JOIN * 0.8) { return sample_; }
    let uv = F.old_axis + vec2f(dot(old, F.old_right) * F.old_fx, -dot(old, F.old_up) * F.old_fy) / z;
    if (any(uv < vec2f(0.0)) || any(uv > vec2f(1.0))) { return sample_; }
    let old_end = dot(ray * edge + F.weather_motion, F.old_ahead);
    var layer = min(far_index(old_end), f32(FAR_KNOTS));
    if (layer < 0.8) { return sample_; }
    if (at_surface) {
        let old_z = textureSampleLevel(last, level_, vec3f(uv, 1.0), 0.0).x;
        if (abs(old_z - old_end) > 0.012 * old_end) { return sample_; }
        layer = count - 1.0;
    }
    let prior = textureSampleLevel(last, level_, vec3f(uv, (layer - 0.5) / count), 0.0);
    let change = abs(prior.a - sample_.a) + abs(dot(prior.rgb - sample_.rgb, vec3f(0.24, 0.66, 0.10)));
    let weight = F.history * (1.0 - smoothstep(0.055, 0.32, change));
    let band = vec4f(sample_.rgb * 0.25 + 0.016, 0.11);
    return mix(sample_, clamp(prior, sample_ - band, sample_ + band), weight);
}

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(result);
    if (any(id.xy >= size.xy)) { return; }
    let uv = (vec2f(id.xy) + 0.5) / vec2f(size.xy);
    let ray = ray_of(uv * vec2f(F.width, F.height));
    let len = length(ray);
    let beam = weather_vector(ray);
    let limit = WEATHER_RANGE / len;
    let low = bank_range(beam, false, limit);
    let high = bank_range(beam, true, limit);
    let front = min(low.x, high.x);
    let hit = min(WEATHER_RANGE, textureLoad(stops, id.xy, 0).g);
    let end = min(beyond(id.xy, size.xy), max(select(JOIN, low.y, low.y > low.x), select(JOIN, high.y, high.y > high.x)));
    let L = incident(ray);
    let view = ray/len;
    let phase = horizon_phase(view);
    let near_t = textureSampleLevel(near_field, level_, vec3f(uv, 1.0), 0.0).a;
    let jitter = select(0.5, 0.12 + 0.76 * fract(unit(hash2(id.x, id.y)) + f32(F.weather_phase) * 0.618034), F.history > 0.0);
    var light = vec3f(0.0);
    var left = 1.0;
    var moment = 0.0;
    var z = front;
    var out_ = vec4f(0.0, 0.0, 0.0, 1.0);
    var surface_light = out_;
    var surface_moment = 0.0;
    for (var i = 0u; i < FAR_KNOTS; i++) {
        let edge = far_edge(i + 1u);
        let stop = min(edge, end);
        if (z < stop && left * near_t > 0.002) {
            // Keep a strict work bound even for a grazing ray through two decks.
            let narrow = F.planet != 0u && abs(beam.y) > 0.6 && edge > 18000.0;
            let budget = select(select(24, 44, F.planet != 0u && F.weather_step <= 1.0), 78, narrow);
            for (var j = 0; j < budget + 4 && z < stop; j++) {
                let in_low = z >= low.x && z < low.y;
                let in_high = z >= high.x && z < high.y;
                if (!in_low && !in_high) {
                    z = min(end, min(select(end, low.x, low.x > z), select(end, high.x, high.x > z)));
                    continue;
                }
                let next = min(stop, min(select(stop, low.y, in_low), select(stop, high.y, in_high)));
                // Split at every entrance as well as every exit. A thin bank can
                // begin and end entirely inside a coarse step through a cloud.
                let boundary = min(select(next, low.x, z < low.x), select(next, high.x, z < high.x));
                let until = min(min(next, boundary), select(next, hit, z < hit));
                // A steep ray through the valley pool can cross it in one far
                // step. Bound the vertical stride as well as its world length.
                var fog_here = in_low;
                var clearance = 0.0;
                var cloud_clearance = 0.0;
                if (F.planet != 0u) {
                    let xz = beam.xz * z;
                    let level = F.fog_origin.y + beam.y*z + dot(xz,xz) / 12742000.0;
                    let datum = air_column(normalize(ray*z - F.middle)).a;
                    let terrain = globe_land(xz, datum);
                    clearance = select(1e6, max(0.0, abs(level - terrain - F.fog_top + 0.5*F.fog_depth) - 0.5*F.fog_depth), in_low);
                    fog_here = clearance < 90.0;
                    let base = F.cloud_base + mix(terrain,datum,smoothstep(0.0,450.0,F.cloud_base));
                    cloud_clearance = max(0.0,abs(level - base - 0.5*F.cloud_depth) - 0.5*F.cloud_depth);
                }
                var stride_y = select(min(27.0, F.cloud_depth / 24.0), min(9.0, F.fog_depth / 12.0), fog_here);
                if (!in_high && !fog_here) { stride_y = max(stride_y, clearance * 0.5); }
                var step_m = (select(51.0, 27.0, fog_here) + z * 0.011) * F.weather_step / len;
                var clear_m = 0.0;
                if (F.planet != 0u) {
                    let air_step = select(27.0 + z*0.006, 13.0 + z*0.003, fog_here);
                    let empty = min(clearance,select(clearance,cloud_clearance,in_high));
                    // A safety margin for relief variation. Outside the
                    // streamed chart both bases vary on the much wider cube
                    // lattice. Never jump a depth knot or an opaque endpoint.
                    let broad = max(abs(beam.x),abs(beam.z))*z > 12288.0;
                    clear_m = min(max(0.0, empty - 18.0) * select(0.39,0.78,broad), select(390.0,970.0,broad));
                    step_m = max(air_step * F.weather_step, clear_m) / len;
                    stride_y = max(stride_y, clear_m);
                }
                let vertical = stride_y * min(F.weather_step, 1.0) / max(abs(beam.y), 0.001);
                let nominal = min(step_m, vertical);
                let dz = min(until - z, max(nominal, (until - z) / max(1.0, f32(budget - j))));
                if (clear_m > 0.0 && dz * len <= clear_m * 1.001) {
                    z += dz;
                    continue;
                }
                let at = z + dz * jitter;
                let p = F.fog_origin + beam * at + vec3f(0.0, dot(beam.xz, beam.xz) * at * at / 12742000.0, 0.0);
                var footprint = dz * len * 0.21;
                if (F.planet != 0u) {
                    footprint = max(footprint, smoothstep(18000.0,WEATHER_RANGE,at*len)*at*len/F.focal);
                }
                var media = vec2f(0.0);
                var orbital = 0.0;
                if (F.planet != 0u) {
                    media = planet_media(p, footprint);
                    orbital = smoothstep(13500.0, 27000.0, at*len);
                } else {
                    media.x = water(p, footprint) * (1.0 - smoothstep(0.74 * limit, limit, at));
                }
                let sigma = media.x + media.y;
                if (sigma > 0.000001) {
                    var source = vec3f(0.0);
                    if (orbital < 1.0) {
                        let tau = contact_tau(p, at * len);
                        let above = water_tau(p, true);
                        var visible = 1.0;
                        if (at < 6500.0 && p.y < 2100.0) {
                            visible = mix(lit_fraction(ray * at, ray * dz), 1.0, smoothstep(4400.0, 6500.0, at));
                        }
                        source = scatter_light(L, vec4f(sigma, visible, tau, above), p);
                    }
                    if (orbital > 0.0) {
                        let point = ray * at - F.middle;
                        let distant = horizon_source(point,p.y*0.001,normalize(point),view,phase,media,
                                                     vec2f(F.cloud_density,F.fog_density),footprint,0.0);
                        source = mix(source, distant, orbital);
                    }
                    let t = exp(-sigma * dz * len);
                    let w = left * (1.0 - t);
                    light += w * droplet(source, uv, at * len * 0.001);
                    moment += w * at;
                    left *= t;
                    if (z < hit) { surface_light = vec4f(light, left); surface_moment = moment; }
                    if (left * near_t <= 0.002) { break; }
                }
                z += dz;
            }
            let depth = moment / max(1.0 - left, 0.0001);
            out_ = reproject(ray, depth, edge, vec4f(light, left), f32(size.z), false);
        }
        textureStore(result, vec3u(id.xy, i), out_);
    }
    let depth = surface_moment / max(1.0 - surface_light.a, 0.0001);
    let here = reproject(ray, depth, hit, surface_light, f32(size.z), true);
    textureStore(result, vec3u(id.xy, FAR_KNOTS), here);
    textureStore(result, vec3u(id.xy, FAR_KNOTS + 1u), vec4f(hit, 0.0, 0.0, 0.0));
}
