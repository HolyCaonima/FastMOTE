//! uses light chart air sky sky-view weather-space weather-shadow
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var<storage, read> trees : array<vec4f>;
@group(0) @binding(2) var crowns : texture_2d_array<f32>;
@group(0) @binding(3) var level_ : sampler;
@group(0) @binding(4) var<uniform> chart : Chart;
@group(0) @binding(5) var depths : texture_depth_2d_array;
@group(0) @binding(6) var nearer : sampler_comparison;
@group(0) @binding(7) var through : texture_2d<f32>;
@group(0) @binding(8) var whole : texture_2d_array<f32>;
@group(0) @binding(9) var added : texture_3d<f32>;
@group(0) @binding(10) var left_ : texture_3d<f32>;
@group(0) @binding(11) var opacity : texture_3d<f32>;
@group(0) @binding(12) var repeat_ : sampler;
@group(0) @binding(13) var many : texture_2d<f32>;

struct Tree {
    @builtin(position) clip : vec4f,
    @location(0) uv : vec2f,
    @location(1) @interpolate(flat) kind : u32,
    @location(2) rel : vec3f,
    @location(3) colour : vec3f,
}

fn plant(i: u32, j: u32, sun: bool) -> Tree {
    let root = trees[j];
    let fir = root.w > 0.0;
    let h = abs(root.w);
    let uv = vec2f(f32(i & 1u), f32(i >> 1u));
    let base = root.xyz - F.eye_rest;
    let facing = select(normalize(-base), F.sun, sun);
    let right = normalize(vec3f(-facing.z, 0.0, facing.x + 0.00001));
    let tilt = cross(right, facing);
    let up = mix(vec3f(0.0, 1.0, 0.0), tilt, 0.75 * facing.y * facing.y);
    let rel = base + h * (vec3f(0.0, 0.5, 0.0) + right * ((uv.x - 0.5) * select(0.98, 0.52, fir)) + up * (uv.y - 0.5));
    var pos : vec4f;
    if (sun) {
        let p = on_chart(chart, rel);
        pos = vec4f(p.xy * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0), p.z, 1.0);
    } else {
        let xy = vec2f(dot(F.right, rel), dot(F.up, rel)) * (2.0 * F.focal) / vec2f(F.width, F.height);
        let w = dot(F.ahead, rel);
        let shift = F.shift * vec2f(2.0, -2.0) / vec2f(F.width, F.height);
        pos = vec4f(xy + shift * w, F.near, w);
    }
    let tint = fract(h * 27.02);
    let grove = sin(root.x * 0.036 + cos(root.z * 0.015)) * cos(root.z * 0.026) + 0.44 * tint;
    let oak = mix(vec3f(0.13, 0.19, 0.049), vec3f(0.49, 0.13, 0.026), smoothstep(0.18, 0.8, grove));
    let colour = select(oak, vec3f(0.041, 0.105, 0.071), fir) * (0.74 + tint * 0.51);
    return Tree(pos, uv, select(6u, 0u, fir) + (j % 6u), rel, colour);
}
@vertex
fn tree(@builtin(vertex_index) i: u32, @builtin(instance_index) j: u32) -> Tree {
    return plant(i, j, false);
}
@vertex
fn sun_tree(@builtin(vertex_index) i: u32, @builtin(instance_index) j: u32) -> Tree {
    return plant(i, j, true);
}
@fragment
fn cutout(t: Tree) {
    if (textureSampleLevel(crowns, level_, t.uv, t.kind, 0.0).a < 0.4) { discard; }
}
@fragment
fn foliage(t: Tree) -> @location(0) vec4f {
    let branch = textureSampleLevel(crowns, level_, t.uv, t.kind, 0.0);
    if (branch.a < 0.42) { discard; }
    let nm = branch.xy * 2.0 - 1.0;
    let view = normalize(t.rel);
    let n = normalize(vec3f(view.z, 0.0, -view.x) * nm.x + vec3f(0.0, nm.y + 0.32, 0.0) - view * 0.62);
    let c = on_chart(chart, t.rel + F.sun * 3.2);
    var visible = 1.0;
    if ((F.flags & NO_SHADOWS) == 0u) {
        visible -= textureSampleCompareLevel(depths, nearer, c.xy, 0, c.z + 0.00008);
    }
    let altitude = max(0.0, (t.rel.y + F.eye_rest.y) * 0.001);
    let sun = SUN_POWER * sun_through(altitude, F.sun.y) * visible * weather_shadow(t.rel);
    let at = inset(vec2f((F.sun.y + 0.3) / 1.3, sqrt(altitude / AIR)), vec2f(128.0, 16.0));
    let sky_light = textureSampleLevel(whole, level_, at, 0, 0.0).rgb + NIGHT
                  + textureSampleLevel(whole, level_, at, 1, 0.0).rgb * 0.58;
    let transmission = 0.14 + 0.39 * pow(max(0.0, dot(view, F.sun)), 4.0);
    let scatter = sun * (transmission + 0.68 * max(dot(n, F.sun), 0.0)) / PI;
    let light = t.colour * branch.b * (scatter + sky_light * mix(0.42, 1.22, t.uv.y));
    return vec4f(through_haze(light, t.clip.xy / vec2f(F.width, F.height), length(t.rel) * 0.001), 1.0);
}
