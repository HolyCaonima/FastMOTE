// WHY: all receivers use the same sheared projection. The horizontal coordinates
// wrap in the wind frame, while the height is clamped to stored boundary values.
fn opacity_at(p: vec3f, cloud: bool, vertical: bool) -> f32 {
    if (weather_rate(cloud)==0.0) { return 0.0; }
    let span = light_span(opacity, p, cloud, repeat_);
    let y = (p.y - span.x) / span.y;
    if (y >= 1.0) { return 0.0; }
    let slices = f32(textureDimensions(opacity).z);
    let uv = light_uv(p.xz + select(sun_slope() * (light_pivot(span)-p.y), vec2f(0.0), vertical));
    let weight = light_weight(uv);
    if (weight == 0.0) { return 0.0; }
    let first = f32(F.planet*PLUME_PLANES);
    let at = vec3f(uv, (first+light_index(saturate(y),span)*(slices-first-1.0-f32(F.planet))+0.5)/slices);
    let tau = textureSampleLevel(opacity, repeat_, at, 0.0);
    let pair = select(tau.xy, tau.zw, vertical);
    return weight * select(pair.y, pair.x, cloud);
}
fn water_tau(p: vec3f, vertical: bool) -> f32 {
    return opacity_at(p, true, vertical) + opacity_at(p, false, vertical);
}
// Tangent coordinates are relative to the eye, without curvature or
// altitude. Clamp the depth alone. Repeating outside the square ghosts.
fn plume_tau(rel: vec3f) -> f32 {
    if (F.planet==0u || F.plume<=0.0 || F.weather_sun.y<=-0.05) { return 0.0; }
    let basis = solar_basis();
    let q = transpose(basis)*(weather_vector(rel)-plume_centre())/plume_extent(basis);
    let uv = q.xy+0.5;
    if (any(abs(q.xy)>=vec2f(0.5)) || q.z>=0.5) { return 0.0; }
    let depth = saturate(0.5-q.z)*f32(4u*PLUME_PLANES);
    let k = min(u32(depth),4u*PLUME_PLANES-1u);
    let size = f32(textureDimensions(opacity).z);
    let taps = textureSampleLevel(opacity,repeat_,vec3f(uv,(f32(k/4u)+0.5)/size),0.0);
    var prev = taps[(k+3u)%4u];
    if (k==0u) { prev=0.0; }
    else if (k%4u==0u) {
        prev=textureSampleLevel(opacity,repeat_,vec3f(uv,(f32(k/4u)-0.5)/size),0.0).w;
    }
    return mix(prev,taps[k%4u],depth-f32(k));
}

fn weather_shadow(rel: vec3f) -> f32 {
    if (!weather_on() || (F.flags & NO_SHADOWS) != 0u) { return 1.0; }
    let p = weather_point(rel);
    let fade = 1.0 - smoothstep(WEATHER_RANGE * 0.78, WEATHER_RANGE, length(rel));
    // The diffuse part of the illumination survives even under a dense overcast.
    return exp(-plume_tau(rel))*mix(1.0, exp(-water_tau(p, false)), fade);
}
