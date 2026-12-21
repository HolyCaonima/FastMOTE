// Near the eye, replace the first piece of the deep shadow with two samples
// of the eroded density. The deep map starts at the end of that piece so no
// droplet on the local segment is counted twice.
fn contact_tau(p: vec3f, distance: f32) -> f32 {
    let cached = water_tau(p, false);
    // A short secondary ray replaces the missing part of the local map at
    // its border and outside it. No periodic light is pulled from behind us.
    if (F.planet != 0u && F.cloud_density > 0.0 && F.weather_sun.y > 0.0) {
        let layer = light_span(opacity,p,true,repeat_);
        let centre = layer.x + 0.5 * layer.y;
        let uv = light_uv(p.xz + sun_slope() * (centre - p.y));
        let outside = 1.0 - light_weight(uv);
        if (outside > 0.0) {
            let n = normalize(globe_rel(p) - F.middle);
            let air = air_column(n);
            let floor_ = mix(globe_land(p.xz, air.a), air.a, smoothstep(0.0, 450.0, F.cloud_base));
            let base = F.cloud_base + floor_;
            let start = max(p.y, base);
            let depth = max(0.0, base + F.cloud_depth - start);
            let beam = vec3f(sun_slope().x, 1.0, sun_slope().y);
            let a = p + beam * (start - p.y + 0.19 * depth);
            let b = a + beam * (0.36 * depth);
            let extinction = planet_water(a, 90.0, true, true) + planet_water(b, 130.0, true, true);
            return cached + outside * extinction * depth * 0.36 * length(beam);
        }
    }
    if (F.weather_step > 0.8 || F.weather_sun.y < 0.0 || cached > 8.0 || distance > 3800.0) { return cached; }
    let reach = select(79.0, 30.0, p.y < F.fog_top);
    let axis = F.weather_sun * reach;
    let local = (water(p + 0.25 * axis, 6.0) + water(p + 0.75 * axis, 6.0)) * (0.5 * reach);
    let corrected = local + water_tau(p + axis, false);
    let weight = (1.0 - smoothstep(2100.0, 3800.0, distance)) * (1.0 - smoothstep(6.0, 8.0, cached));
    return mix(cached, corrected, weight);
}
