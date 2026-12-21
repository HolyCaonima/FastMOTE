// WHY: at a ridge the four neighbouring rays may hit different mountains. Use
// only endpoints on this slope. The regular prefix is the fallback when all
// four land across the silhouette. A bilinear depth test alone left dark rims.
fn on_slope(uv: vec2f, z: f32, fallback: vec4f) -> vec4f {
    let size = textureDimensions(distant);
    let p = uv * vec2f(size.xy) - 0.5;
    let f = fract(p);
    var light = vec4f(0.0);
    var sum = 0.0;
    for (var k = 0; k < 4; k++) {
        let d = vec2i(k & 1, k >> 1);
        let pos = clamp(vec2i(floor(p)) + d, vec2i(0), vec2i(size.xy) - 1);
        let depth = textureLoad(distant, vec3i(pos, i32(FAR_KNOTS) + 1), 0).x;
        let xy = select(1.0 - f, f, d != vec2i(0));
        let weight = xy.x * xy.y * (1.0 - smoothstep(0.003, 0.025, abs(z - depth) / z));
        light += weight * textureLoad(distant, vec3i(pos, i32(FAR_KNOTS)), 0);
        sum += weight;
    }
    return mix(fallback, light / max(sum, 1e-6), smoothstep(0.015, 0.22, sum));
}

// Compose disjoint optical paths at this pixel's own opaque hit.
fn weather_result(light: vec3f, at: vec2f, z: f32) -> vec4f {
    if (!weather_on()) { return vec4f(light, 1.0); }
    let uv = at / vec2f(F.width, F.height);
    let count = f32(textureDimensions(fog).z);
    let layer = fog_index(z, count);
    let v = textureSampleLevel(fog, level_, vec3f(uv, (max(layer, 1.0) - 0.5) / count), 0.0);
    let near_ = mix(vec4f(0.0, 0.0, 0.0, 1.0), v, min(select(layer * layer, layer, F.planet == 1u), 1.0));
    var volume = near_;
    if (z > JOIN && near_.a > 0.001) {
        let far_layer = min(far_index(z), f32(FAR_KNOTS));
        let layers = f32(textureDimensions(distant).z);
        let w = (max(far_layer, 1.0) - 0.5) / layers;
        let f = textureSampleLevel(distant, level_, vec3f(uv, w), 0.0);
        var far_ = mix(vec4f(0.0, 0.0, 0.0, 1.0), f, min(far_layer, 1.0));
        if (z < WEATHER_RANGE) {
            far_ = on_slope(uv, z, far_);
        }
        volume = vec4f(near_.rgb + near_.a * far_.rgb, near_.a * far_.a);
    }
    if (F.weather_debug == 1u) { return vec4f(volume.a); }
    if (F.weather_debug == 2u) { return volume; }
    let loss = lost_in_shadow(uv, length(ray_of(at)) * z * 0.001);
    return vec4f(max(light - loss, vec3f(0.0)) * volume.a + volume.rgb, volume.a);
}
fn in_fog(light: vec3f, at: vec2f, z: f32) -> vec3f {
    return weather_result(light, at, z).rgb;
}
