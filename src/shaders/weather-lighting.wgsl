// A droplet has one angular response from the raster slabs to orbit.
// Only the estimates of incident sunlight and skylight change with scale.
struct WaterLight {
    depth : vec2f, // optical depths towards the sun and straight up
    diffuse : vec2f, // energy reaching the two broader lobes
}
struct Daylight {
    beam : vec3f,
    upper : vec3f,
    diffuse : vec3f,
    ground : vec3f,
}
struct Lighting {
    day : Daylight,
    phase : vec4f,
    back : f32,
}
fn daylight_at(datum: f32, mu: f32) -> Daylight {
    let upper = datum + 0.001 * max(1.0, max(F.fog_top, F.cloud_base + F.cloud_depth));
    let at = inset(vec2f((mu + 0.3) / 1.3, sqrt(clamp(datum / AIR, 0.0, 1.0))), vec2f(128.0, 16.0));
    let base = textureSampleLevel(whole, level_, at, 0, 0.0).rgb;
    let rise = textureSampleLevel(whole, level_, at, 1, 0.0).rgb;
    let direct = SUN_POWER * sun_through(datum, mu);
    let sky_light = max(vec3f(0.0), base * 0.86 + rise * 0.5) + NIGHT;
    let bounce = (direct * max(mu, 0.0) / PI + sky_light) * vec3f(0.16, 0.137, 0.105);
    return Daylight(direct,SUN_POWER*sun_through(upper,mu),sky_light,bounce);
}
fn daylight() -> Daylight {
    return daylight_at(max(0.0,F.high-F.fog_origin.y*0.001),F.weather_sun.y);
}
fn on_ray(day: Daylight, ray: vec3f) -> Lighting {
    let nu = clamp(dot(normalize(ray), F.sun), -1.0, 1.0);
    let phase = water_phase(nu);
    let orders = vec4f(phase, 0.56 * hg(nu, 0.49), 0.36 * hg(nu, 0.21), 0.24 / (4.0 * PI));
    return Lighting(day, orders, smoothstep(0.56, 0.99, nu));
}
fn incident(ray: vec3f) -> Lighting {
    return on_ray(daylight(),ray);
}

// A distant column has no filtered neighbours. Use its optical depths
// with the same attenuation as the centre tap in weather-diffuse.
fn column_energy(depth: vec2f, cloud: bool) -> vec2f {
    return exp(-depth*select(WATER_DIFFUSE.yw,WATER_DIFFUSE.xz,cloud));
}

fn water_source(L: Lighting, height: f32, sigma: f32, visible: f32, incoming: WaterLight) -> vec3f {
    let f = saturate(height / max(1.0, max(F.fog_top, F.cloud_base + F.cloud_depth)));
    let sun = mix(L.day.beam, L.day.upper, f);
    let tau = max(incoming.depth.x, 0.0);
    let local = exp(-tau);
    let indirect = incoming.diffuse;
    let powder = 1.0 - exp(-235.0 * sigma);
    let multiple = F.scatter * (0.38 + 0.62 * powder);
    let paths = vec4f(local, exp(-0.52 * tau), indirect.x, sqrt(indirect.x));
    let beams = vec4f(visible, mix(visible, 1.0, 0.06), mix(visible, 1.0, 0.15), mix(visible, 1.0, 0.32));
    let orders = vec4f(mix(0.65 + 0.42 * powder, 1.0, L.back), vec3f(multiple));
    let ambient = L.day.diffuse * (0.125 + 0.55 * exp(-0.81 * incoming.depth.y) + 0.32 * multiple * indirect.y)
                + L.day.ground * (0.19 + 0.18 * multiple) * exp(-0.22 * incoming.depth.y);
    return ambient + sun * dot(paths * beams, L.phase * orders);
}
