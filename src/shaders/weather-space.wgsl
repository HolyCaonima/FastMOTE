// WHY: one coordinate system for the camera, the sun and the surface receivers.
// A full repeat is 16384 m for clouds and 4096 m for mist. The lateral phase is
// reduced in double precision on the host before any f32 arithmetic.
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
fn weather_on() -> bool { return F.fog_density + F.cloud_density + F.plume > 0.0; }
fn weather_rate(cloud: bool) -> f32 { return select(F.fog_density + F.plume, F.cloud_density, cloud); }
fn weather_span(cloud: bool) -> vec2f {
    return select(vec2f(F.fog_top - F.fog_depth, F.fog_depth), vec2f(F.cloud_base, F.cloud_depth), cloud);
}
fn sun_slope() -> vec2f {
    // Keep the shadow finite as the sun crosses the horizon.
    return F.weather_sun.xz / max(0.105, F.weather_sun.y);
}
