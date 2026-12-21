//! uses weather-space
// A shallow water-content model in the translating wind frame. R and G store
// vapour and condensate, B a vertical displacement and A moisture near land.
// R + G is preserved by the local phase change. Advection is semi-Lagrangian.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var prior : texture_2d<f32>;
@group(0) @binding(4) var relief : texture_2d<f32>;
@group(0) @binding(5) var next_state : texture_storage_2d<rgba16float, write>;

fn land(uv: vec2f) -> f32 {
    return textureSampleLevel(relief, repeat_, uv, 0.0).r;
}
@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let grid = textureDimensions(next_state);
    if (any(id.xy >= grid)) { return; }
    let uv = (vec2f(id.xy) + 0.5) / vec2f(grid);
    let a = textureSampleLevel(grain, repeat_, vec3f(uv.x, 0.31, uv.y) + vec3f(0.245,0.0,0.097), 0.0);
    let b = textureSampleLevel(grain, repeat_, vec3f(uv * 3.0, 0.58 + F.shear * 0.0004), 0.0);
    let place = uv + F.weather_drift / SKY_PERIOD + 0.5;
    let d = 0.006;
    let slope = vec2f(land(place + vec2f(d,0.0)) - land(place - vec2f(d,0.0)),
                      land(place + vec2f(0.0,d)) - land(place - vec2f(0.0,d))) * 4.0;
    let uphill = dot(slope, F.wind_axis);
    let water = exp(-12.0 * land(place)) * F.has_relief;
    let thermal = clamp((0.71 * b.r + 0.29 * a.b - 0.5) * 2.9 + uphill * 0.74, -1.0, 1.0);
    let supply = clamp(0.53 + 0.74 * (a.r - 0.5) + 0.14 * (a.g - 0.5) + 0.07 * water, 0.04, 1.0);
    let ground = saturate(0.30 + 0.50 * water + 0.34 * (b.g - 0.5) + 0.24 * uphill);
    let dt = max(0.0, F.climate_step);
    let flow = vec2f(b.g - 0.5, b.b - 0.5) * 36.0 + vec2f(-slope.y, slope.x) * 6.5;
    let old = textureSampleLevel(prior, repeat_, uv - flow * dt / SKY_PERIOD, 0.0);
    let fresh = F.climate_step < 0.0;
    let lift = select(mix(old.b, thermal, 1.0 - exp(-dt * 0.21)), thermal, fresh);
    let low = select(mix(old.a, ground, 1.0 - exp(-dt * 0.32)), ground, fresh);
    let total = select(mix(old.r + old.g, supply, 1.0 - exp(-dt * 0.06)), supply, fresh);
    let saturated = 0.44 - 0.18 * lift - 0.035 * low;
    let goal = max(total - saturated, 0.0);
    let k = select(0.13, 0.32, goal > old.g);
    let condensed = min(total, select(mix(old.g, goal, 1.0 - exp(-dt * k)), goal, fresh));
    textureStore(next_state, id.xy, vec4f(total - condensed, condensed, lift, low));
}
