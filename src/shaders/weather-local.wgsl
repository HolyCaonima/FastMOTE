// Local coordinates are a temporary tangent basis, never a noise projection.
fn globe_rel(p: vec3f) -> vec3f {
    let vertical = p.y - F.fog_origin.y - dot(p.xz, p.xz) / 12742000.0;
    return F.weather_east * p.x + F.weather_north * p.z - normalize(F.middle) * vertical;
}
fn globe_land(xz: vec2f, fallback: f32) -> f32 {
    let r = max(abs(xz.x), abs(xz.y));
    if (r >= 12100.0) { return fallback; }
    let outside = textureSampleLevel(climate, repeat_, xz / 24576.0 + 0.5, 0.0).r;
    if (r >= 500.0) { return mix(outside, fallback, smoothstep(8200.0, 12100.0, r)); }
    let inside = textureSampleLevel(climate, repeat_, xz / 1024.0 + 0.5, 0.0).g;
    return mix(inside, outside, smoothstep(350.0, 500.0, r));
}
fn local_phase(rel: vec3f, n: vec3f) -> vec3f {
    return F.globe_eye + rel - cross(F.world_drift, n + normalize(F.middle));
}
fn linked_media(p: vec3f, footprint: f32, page: u32) -> vec2f {
    let rel = globe_rel(p);
    let n = normalize(rel - F.middle);
    let air = linked_air(n,page);
    let land = globe_land(p.xz, terrain_datum(air));
    return globe_density(n, local_phase(rel, n), p.y, air, land, footprint,
                         vec2f(F.cloud_density, F.fog_density), false);
}
fn planet_media(p: vec3f, footprint: f32) -> vec2f {
    return linked_media(p,footprint,PAGE_NONE);
}
fn planet_water(p: vec3f, footprint: f32, cloud: bool, coarse: bool) -> f32 {
    return planet_interval(p,0.0,footprint,cloud,coarse);
}
fn planet_interval(p: vec3f, span: f32, footprint: f32, cloud: bool, coarse: bool) -> f32 {
    let rel = globe_rel(p);
    let n = normalize(rel - F.middle);
    let air = air_column(n);
    var land = terrain_datum(air);
    if (!cloud || F.cloud_base < 450.0) { land = globe_land(p.xz, land); }
    let rates = select(vec2f(0.0, F.fog_density), vec2f(F.cloud_density, 0.0), cloud);
    let sigma = globe_layers(n, local_phase(rel, n), p.y, span, air, land, footprint, rates, coarse);
    return sigma.x + sigma.y;
}
