//! uses light chart air sky weather-space weather-shadow weather-visibility
// WHY: air between the eye and the water also sees shadows. Integrate the
// single-scattered sunlight removed by water, leaving sky and bounce alone.
// The same loss is applied to opaque endpoints and to every droplet source.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var opacity : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var through : texture_2d<f32>;
@group(0) @binding(4) var level_ : sampler;
@group(0) @binding(5) var many : texture_2d<f32>;
@group(0) @binding(6) var deficit : texture_storage_3d<rgba16float, write>;
@group(0) @binding(7) var<uniform> charts : array<Chart, ON_HAND>;
@group(0) @binding(8) var depths : texture_depth_2d_array;
@group(0) @binding(9) var nearer : sampler_comparison;

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(deficit);
    if (any(id.xy >= size.xy)) { return; }
    let uv = (vec2f(id.xy) + 0.5) / vec2f(size.xy);
    let ray = normalize(ray_of(uv * vec2f(F.width, F.height)));
    let mu = dot(ray, normalize(-F.middle));
    let nu = clamp(dot(ray, F.sun), -1.0, 1.0);
    let gas = gas_phase(nu);
    let dust = dust_phase(nu);
    var loss = vec3f(0.0);
    var trans = vec3f(1.0);
    var start = 0.0;
    for (var i = 0u; i < size.z; i++) {
        let s = f32(i + 1u) / f32(size.z);
        let end = SHAFT_LENGTH * s * s;
        let t = (start + end) * 0.5;
        let h = height_after(F.high, mu, t);
        let m = linear_air(height_after(F.high, mu, start), height_after(F.high, mu, end));
        let sun = sun_through(h, (F.weather_sun.y * (SEA + F.high) + nu * t) / (SEA + h));
        let step_ = exp(-m.lost * (end - start));
        var terrain = 1.0;
        if (t < 4.8) {
            terrain = mix(lit_fraction(ray * (t * 1000.0), ray * ((end - start) * 1000.0)),
                          1.0, smoothstep(3.6, 4.8, t));
        }
        let blocked = 1.0 - terrain * 0.5 * (weather_shadow(ray * mix(start, end, 0.25) * 1000.0)
                                 + weather_shadow(ray * mix(start, end, 0.75) * 1000.0));
        loss += trans * SUN_POWER * sun * (gas * m.gas + dust * m.dust) * blocked
              * (1.0 - step_) / max(m.lost, vec3f(1e-7));
        trans *= step_;
        textureStore(deficit, vec3u(id.xy, i), vec4f(loss, 0.0));
        start = end;
    }
}
