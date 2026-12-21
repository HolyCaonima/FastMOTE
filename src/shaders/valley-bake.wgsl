//! uses field
// WHY: a fixed, repeatable valley for the fog experiment, using the world's gradient
// noise and ridge octave. Spend more vertices near the winding river and the camera.
@group(0) @binding(0) var<storage, read_write> terrain : array<vec4f>;

fn wave(p: vec2f, seed: u32) -> f32 {
    let q = vec3f(p, 0.37);
    return noise(vec3i(floor(q)), fract(q), seed);
}

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let side = u32(round(sqrt(f32(arrayLength(&terrain)))));
    if (any(id.xy >= vec2u(side))) { return; }
    let uv = vec2f(id.xy) / f32(side - 1u) * 2.0 - 1.0;
    let p = uv * (1700.0 + uv * uv * 7300.0);
    let river = 265.0 * sin(p.y * 0.0025) + 255.0 * sin(p.y * 0.00095);
    let lateral = abs(p.x - river + 85.0 * wave(p / 420.0, 5u));
    let valley = smoothstep(38.0, 1550.0, lateral + max(0.0, abs(p.y) - 2100.0) * 0.38);
    var ridges = 0.0;
    var scale = 2600.0;
    let warp = p + 180.0 * vec2f(wave(p / 660.0, 8u), wave(p / 750.0, 9u));
    for (var i = 0u; i < 10u; i++) {
        let a = wave(warp / scale, i + 63u);
        ridges += scale * octave(a, vec2f(0.043, 0.86));
        scale *= 0.51;
    }
    let shore = smoothstep(75.0, 300.0, lateral);
    let far = smoothstep(2150.0, 7300.0, length(p));
    let fold = 0.62 + 0.38 * sin(p.y * 0.0034 + p.x * 0.0018 + 1.9 * wave(p / 1000.0, 38u));
    let hill = lateral * (0.185 + 0.18 * fold) + ridges * (0.42 + 0.56 * far)
             + 240.0 * wave(p / 1380.0, 4u) + 170.0 * fold;
    let base = 12.0 + 12.0 * wave(p / 335.0, 6u) + shore * (27.0 + 24.0 * wave(p / 137.0, 7u));
    let far_ridge = far * (500.0 + 750.0 * wave(p / 2350.0, 3u) + 255.0 * fold);
    // A distant pass follows the river to the east. Leave room for low light
    // to get between the spurs instead of putting a continuous wall at its end.
    let pass_ = smoothstep(950.0, 5100.0, p.y) * (1.0 - smoothstep(200.0, 3500.0, abs(p.x - p.y * 0.44)));
    let elevation = (1.0 - 0.38 * far) * mix(1.0, 0.32, pass_);
    let h = base + (max(hill, 0.0) * (0.15 * shore + 0.85 * valley) + far_ridge) * elevation;
    terrain[id.y * side + id.x] = vec4f(p.x, max(h, 25.0), p.y, h);
}
