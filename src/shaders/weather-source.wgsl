// WHY: sky, solid hits and volume samples share the planet's aerial perspective.
fn droplet(source: vec3f, uv: vec2f, km: f32) -> vec3f {
    let s = sqrt(clamp(km / F.haze_far, 0.0, 1.0)) * 32.0;
    let coord = vec3f(uv, (max(s, 1.0) - 0.5) / 32.0);
    let added_light = textureSampleLevel(added, level_, coord, 0.0).rgb;
    let trans = textureSampleLevel(left_, level_, coord, 0.0).rgb;
    let light = mix(source, source * trans + added_light, min(s, 1.0));
    return max(vec3f(0.0), light - lost_in_shadow(uv, km));
}
