// WHY: all receivers use the same sheared projection. The horizontal coordinates
// wrap in the wind frame, while the height is clamped to stored boundary values.
fn opacity_at(p: vec3f, cloud: bool, vertical: bool) -> f32 {
    let span = weather_span(cloud);
    let y = (p.y - span.x) / span.y;
    if (y >= 1.0 || weather_rate(cloud) == 0.0) { return 0.0; }
    let slices = f32(textureDimensions(opacity).z);
    let uv = (p.xz + select(sun_slope() * (span.y * (0.5 - y)), vec2f(0.0), vertical))
           / SKY_PERIOD;
    let at = vec3f(uv, (saturate(y) * (slices - 1.0) + 0.5) / slices);
    let tau = textureSampleLevel(opacity, repeat_, at, 0.0);
    let pair = select(tau.xy, tau.zw, vertical);
    return select(pair.y, pair.x, cloud);
}
fn water_tau(p: vec3f, vertical: bool) -> f32 {
    return opacity_at(p, true, vertical) + opacity_at(p, false, vertical);
}
fn weather_shadow(rel: vec3f) -> f32 {
    if (!weather_on() || (F.flags & NO_SHADOWS) != 0u) { return 1.0; }
    let p = weather_point(rel);
    let fade = 1.0 - smoothstep(WEATHER_RANGE * 0.78, WEATHER_RANGE, length(rel));
    // The diffuse part of the illumination survives even under a dense overcast.
    return mix(1.0, exp(-water_tau(p, false)), fade);
}
