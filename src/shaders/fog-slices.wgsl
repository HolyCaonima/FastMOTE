//! uses optical-profile light chart fog-grid weather-space weather-page-grid weather-dictionary weather-detail weather-pages weather-cube weather-virtual weather-globe optical-shell optical-sun weather-local weather-tree weather-find optical-polynomial optical-water optical-leaf weather-density weather-shadow weather-contact weather-visibility optical-contact
// WHY: the hardware clips each near slab to the banks before shading it. A single
// fragment sees both media so overlapping layers have no drawing order.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var<uniform> charts : array<Chart, ON_HAND>;
@group(0) @binding(4) var depths : texture_depth_2d_array;
@group(0) @binding(5) var nearer : sampler_comparison;
@group(0) @binding(6) var opacity : texture_3d<f32>;
@group(0) @binding(7) var climate : texture_2d<f32>;
@group(0) @binding(8) var world : texture_3d<f32>;
@group(0) @binding(11) var<uniform> page_table : array<vec4i,PAGE_SLOTS>;
@group(0) @binding(9) var<storage, read> weather_nodes : array<MediumNode>;
@group(0) @binding(10) var medium_atlas : texture_3d<f32>;

@group(0) @binding(12) var<storage,read> envelopes : array<OpticalBounds>;

struct Slice {
    @builtin(position) at : vec4f,
    @location(0) uv : vec2f,
    @location(1) @interpolate(flat) span : vec2f,
}

fn bounds_of(span: vec2f, slope: f32, a: f32, b: f32, cloud: bool) -> vec2f {
    if (weather_rate(cloud) <= 0.0) { return vec2f(1.0, 0.0); }
    let layer = weather_span(cloud);
    let low = (layer.x - F.fog_origin.y - 2.0) / span;
    let high = (layer.x + layer.y - F.fog_origin.y) / span;
    return saturate(vec2f(min(a, b) - max(high.x, high.y), max(a, b) - min(low.x, low.y)) / slope);
}

@vertex
fn corner(@builtin(vertex_index) v: u32, @builtin(instance_index) i: u32) -> Slice {
    let span = vec2f(fog_edge(i), fog_edge(i + 1u));
    let up = normalize(-F.middle);
    let slope = dot(F.up, up) * F.height / F.focal;
    var bounds = vec2f(0.0, 1.0);
    if (slope > 0.05 && i > 0u) {
        let a = dot(ray_of(vec2f(0.0)), up);
        let b = dot(ray_of(vec2f(F.width, 0.0)), up);
        let high = bounds_of(span, slope, a, b, true);
        let low = bounds_of(span, slope, a, b, false);
        bounds = vec2f(min(high.x, low.x), max(high.y, low.y));
    }
    let uv = vec2f(f32(v & 1u), bounds[v >> 1u]);
    let tile = (vec2f(fog_tile(i)) + uv) / vec2f(f32(ACROSS), f32(ROWS));
    return Slice(vec4f(tile * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0), 0.0, 1.0), uv, span);
}

// When crossing very thin layers, integrate only the covered portion of a
// slab. Even a ten metre bank survives a steep crossing of a sixty metre slab.
fn slab(p: vec3f, delta: vec3f, width: f32, cloud: bool) -> f32 {
    if (weather_rate(cloud) <= 0.0) { return 0.0; }
    let layer = weather_span(cloud);
    let dy = max(abs(delta.y), 0.0001);
    let clip = clamp((layer.x + vec2f(0.0, layer.y) - p.y) / dy, vec2f(-0.5), vec2f(0.5));
    if (clip.y <= clip.x) { return 0.0; }
    let mid = p + delta * ((clip.y + clip.x) * 0.5 * sign(delta.y));
    let cover = clip.y - clip.x;
    let metres = length(delta) * cover;
    let spacing = select(16.0,25.0,cloud);
    let stride = spacing * clamp(F.weather_step, 0.74, 1.25);
    let samples = clamp(ceil(max(metres / stride, cover * dy * 7.0 / layer.y)), 1.0, 5.0);
    var sum = 0.0;
    for (var j = 0u; j < u32(samples); j++) {
        let offset = (f32(j) + 0.5) / samples - 0.5;
        let point = mid + delta * (offset * cover);
        sum += water_at(point, width * cover / samples, cloud, false);
    }
    return cover * sum / samples;
}

@fragment
fn deposit(s: Slice) -> @location(0) vec4f {
    let ray = ray_of(s.uv * vec2f(F.width, F.height));
    let z = 0.5 * (s.span.x + s.span.y);
    let rel = ray * z;
    let diff = ray * (s.span.y - s.span.x);
    let p = weather_point(rel);
    let delta = weather_vector(diff);
    let width = length(diff) * 0.32;
    var sigma = 0.0;
    if (F.planet!=0u) {
        let chord = camera_water(rel,diff,delta.y);
        sigma = chord.x+chord.y;
    } else {
        sigma = slab(p,delta,width,false)+slab(p,delta,width,true);
    }
    if (sigma <= 1e-7) { return vec4f(0.0); }
    return vec4f(sigma, lit_fraction(rel, diff), contact_tau(p, length(rel), sigma)+plume_tau(rel), water_tau(p, true));
}
