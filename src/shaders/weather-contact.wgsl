// Both near and far samples need the same missing sunlight when a low
// sun projects the cloud outside the local light cache.
fn missing_sun(p: vec3f) -> f32 {
    if (F.cloud_density <= 0.0 || F.weather_sun.y <= 0.0) { return 0.0; }
    let span = light_span(opacity, p, true, repeat_);
    let uv = light_uv(p.xz + sun_slope() * (light_pivot(span)-p.y));
    return 1.0 - light_weight(uv);
}

fn extend_sun(p: vec3f, cached: f32, missing: f32) -> f32 {
    if (missing <= 0.0) { return cached; }
    let origin = globe_rel(p)-F.middle;
    let mu = dot(normalize(origin),F.sun);
    // The missing part of the projected map has the same spherical
    // continuation as a terrain receiver. A settled bank still uses
    // the height of the local streaming field.
    var offset = 0.0;
    if (F.cloud_base<450.0) {
        let air = air_column(normalize(origin));
        let follow = 1.0-smoothstep(0.0,450.0,F.cloud_base);
        offset = follow*(globe_land(p.xz,air.a)-air.a);
    }
    let tau = outside_tau(origin,p.y-offset,mu,125.0);
    return cached+missing*tau;
}

fn valley_contact(p: vec3f, distance: f32, cached: f32) -> f32 {
    if (F.weather_step > 0.8 || F.weather_sun.y < 0.0 || cached > 8.0 || distance > 3800.0) { return cached; }
    let reach = select(79.0, 30.0, p.y < F.fog_top);
    let axis = F.weather_sun * reach;
    let local = (valley_water(p + 0.25 * axis, 6.0) + valley_water(p + 0.75 * axis, 6.0)) * (0.5 * reach);
    let corrected = local + water_tau(p + axis, false);
    let weight = (1.0 - smoothstep(2100.0, 3800.0, distance)) * (1.0 - smoothstep(6.0, 8.0, cached));
    return mix(cached, corrected, weight);
}
