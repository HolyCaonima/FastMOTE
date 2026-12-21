// WHY: build a seamless volume once. Filtering the individual octaves in a mip
// chain keeps cellular detail out of samples whose footprints are already larger.
@group(0) @binding(0) var noise_out : texture_storage_3d<rgba8unorm, write>;
@group(0) @binding(1) var parent_noise : texture_3d<f32>;
@group(0) @binding(2) var linear_ : sampler;

fn weather_hash(p: vec3i, period: i32) -> u32 {
    let c = vec3u(p & vec3i(period - 1));
    return hash(c.x + (c.y << 8u) + (c.z << 16u) + u32(period) * 0x1738u);
}

fn gradient(q: vec3f, period: i32) -> f32 {
    let p = q * f32(period);
    let r = fract(p);
    let w = r * r * r * (r * (r * 6.0 - 15.0) + 10.0);
    let base = vec3i(floor(p));
    var v = 0.0;
    for (var i = 0; i < 8; i++) {
        let d = vec3i(i & 1, (i >> 1) & 1, (i >> 2) & 1);
        let h = weather_hash(base + d, period);
        let g = unpack4x8snorm(h).xyz;
        let weight = select(1.0 - w, w, d != vec3i(0));
        v += dot(g, r - vec3f(d)) * weight.x * weight.y * weight.z;
    }
    return v;
}

fn cellular(q: vec3f, period: i32) -> f32 {
    let p = q * f32(period);
    let cell = vec3i(floor(p));
    let r = fract(p);
    var d2 = 1.0;
    for (var i = 0; i < 27; i++) {
        let d = vec3i(i % 3, (i / 3) % 3, i / 9) - 1;
        let f = unpack4x8unorm(weather_hash(cell + d, period)).xyz;
        let v = vec3f(d) + f * 0.82 + 0.09 - r;
        d2 = min(d2, dot(v, v));
    }
    return 1.0 - sqrt(d2);
}

@compute @workgroup_size(4, 4, 4)
fn seed(@builtin(global_invocation_id) id: vec3u) {
    let uv = (vec3f(id) + 0.5) / vec3f(textureDimensions(noise_out));
    let broad = gradient(uv, 4) + 0.52 * gradient(uv, 8) + 0.25 * gradient(uv, 16);
    let billows = cellular(uv, 8);
    let detail = cellular(uv, 16);
    let ridges = gradient(uv, 32);
    textureStore(noise_out, id, vec4f(0.5 + broad * 0.95, billows, detail, 0.5 + ridges));
}

@compute @workgroup_size(4, 4, 4)
fn down(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(noise_out);
    if (any(id >= size)) { return; }
    textureStore(noise_out, id, textureSampleLevel(parent_noise, linear_, (vec3f(id) + 0.5) / vec3f(size), 0.0));
}
