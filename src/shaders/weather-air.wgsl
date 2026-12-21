// WHY: an extinction event at d replaces only the light beyond d. Retain
// the air in front, including the direct sunlight lost in the cloud shadow.
fn lost_in_shadow(uv: vec2f, km: f32) -> vec3f {
    if (F.shafts == 0.0) { return vec3f(0.0); }
    let count = f32(textureDimensions(shafts).z);
    let s = sqrt(saturate(km / SHAFT_LENGTH)) * count;
    let coord = vec3f(uv, (max(s, 1.0) - 0.5) / count);
    return textureSampleLevel(shafts, level_, coord, 0.0).rgb * (F.shafts * min(s * s, 1.0));
}
