// Near the eye, replace the first piece of the deep shadow with two samples
// of the eroded density. The deep map starts at the end of that piece so no
// droplet on the local segment is counted twice.
fn contact_tau(p: vec3f, distance: f32) -> f32 {
    let cached = water_tau(p, false);
    if (F.weather_step > 0.8 || F.weather_sun.y < 0.0 || cached > 8.0 || distance > 3800.0) { return cached; }
    let reach = select(79.0, 30.0, p.y < F.fog_top);
    let axis = F.weather_sun * reach;
    let local = (water(p + 0.25 * axis, 6.0) + water(p + 0.75 * axis, 6.0)) * (0.5 * reach);
    let corrected = local + water_tau(p + axis, false);
    let weight = (1.0 - smoothstep(2100.0, 3800.0, distance)) * (1.0 - smoothstep(6.0, 8.0, cached));
    return mix(cached, corrected, weight);
}
