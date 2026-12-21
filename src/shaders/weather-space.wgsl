// WHY: one coordinate system for the camera, the sun and the surface receivers.
// Only the valley repeats at the periods below. On the globe SKY_PERIOD is
// the width of the local light cache, independent of the density field.
const SKY_PERIOD = 16384.0;
const MIST_PERIOD = 4096.0;
const WEATHER_RANGE = 28672.0;
const SHAFT_LENGTH = 12.0; // kilometres

fn weather_vector(rel: vec3f) -> vec3f {
    return vec3f(dot(F.weather_east, rel), dot(normalize(-F.middle), rel), dot(F.weather_north, rel));
}
fn weather_point(rel: vec3f) -> vec3f {
    let p = weather_vector(rel);
    return F.fog_origin + p + vec3f(0.0, dot(p.xz, p.xz) / 12742000.0, 0.0);
}
fn weather_on() -> bool {
    return F.fog_density + F.cloud_density + F.plume > 0.0 &&
           (F.planet == 0u || F.fog_origin.y < F.land_limit + WEATHER_RANGE);
}
fn weather_rate(cloud: bool) -> f32 { return select(F.fog_density + select(F.plume, 0.0, F.planet != 0u), F.cloud_density, cloud); }
fn nominal_span(cloud: bool) -> vec2f {
    return select(vec2f(F.fog_top - F.fog_depth, F.fog_depth), vec2f(F.cloud_base, F.cloud_depth), cloud);
}
fn weather_span(cloud: bool) -> vec2f {
    if (F.planet == 0u) { return nominal_span(cloud); }
    // Conservative altitude bounds. The actual base follows the mountain.
    let low = F.fog_top - F.fog_depth - 2100.0;
    let follow = 1.0 - smoothstep(0.0, 450.0, F.cloud_base);
    let layer = vec2f(F.cloud_base - 2000.0*follow, F.cloud_depth + 2300.0 + 10200.0*follow);
    return select(vec2f(low, F.land_limit - low), layer, cloud);
}
fn light_origin() -> vec2f {
    return select(vec2f(0.0), F.light_offset, F.planet == 1u);
}
fn light_uv(xz: vec2f) -> vec2f {
    return (xz - light_origin()) / SKY_PERIOD + select(0.0, 0.5, F.planet != 0u);
}
fn light_weight(uv: vec2f) -> f32 {
    if (F.planet == 0u) { return 1.0; }
    let d = abs(uv - 0.5);
    return 1.0 - smoothstep(0.39, 0.49, max(d.x, d.y));
}
// Keep the resolution of the optical cache as a deck approaches the ground.
fn column_span(cloud: bool, land: f32) -> vec2f {
    if (F.planet == 0u) { return nominal_span(cloud); }
    let follow = select(1.0, 1.0 - smoothstep(0.0, 450.0, F.cloud_base), cloud);
    return nominal_span(cloud) + vec2f(land * follow, 2300.0 * (1.0 - follow));
}
// A final metadata plane stores the ground elevation of each column.
fn light_span(map: texture_3d<f32>, p: vec3f, cloud: bool, linear_: sampler) -> vec2f {
    if (F.planet == 0u || (cloud && F.cloud_base >= 450.0)) { return weather_span(cloud); }
    let size = f32(textureDimensions(map).z);
    let land = textureSampleLevel(map, linear_, vec3f(light_uv(p.xz), 1.0 - 0.5 / size), 0.0).r;
    return column_span(cloud, land);
}
fn sun_slope() -> vec2f {
    // Keep the shadow finite as the sun crosses the horizon.
    return F.weather_sun.xz / max(0.105, F.weather_sun.y);
}
