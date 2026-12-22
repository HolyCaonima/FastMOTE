// Local direct, angularly broadened forward scattering, spatially transported
// light and a broad final lobe. All terms use MOTE's spectral sunlight and sky.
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
fn hg(mu: f32, g: f32) -> f32 {
    let m = 1.0 + g * g - 2.0 * g * mu;
    return (1.0 - g * g) * inverseSqrt(m * m * m) / (4.0 * PI);
}
fn daylight() -> Daylight {
    let mu = F.weather_sun.y;
    let datum = max(0.0, F.high - F.fog_origin.y * 0.001);
    let upper = datum + 0.001 * max(1.0, max(F.fog_top, F.cloud_base + F.cloud_depth));
    let at = inset(vec2f((mu + 0.3) / 1.3, sqrt(clamp(datum / AIR, 0.0, 1.0))), vec2f(128.0, 16.0));
    let base = textureSampleLevel(whole, level_, at, 0, 0.0).rgb;
    let rise = textureSampleLevel(whole, level_, at, 1, 0.0).rgb;
    let direct = SUN_POWER * sun_through(datum, mu);
    let sky_light = max(vec3f(0.0), base * 0.86 + rise * 0.5) + NIGHT;
    let bounce = (direct * max(mu, 0.0) / PI + sky_light) * vec3f(0.16, 0.137, 0.105);
    return Daylight(direct,SUN_POWER*sun_through(upper,mu),sky_light,bounce);
}
fn on_ray(day: Daylight, ray: vec3f) -> Lighting {
    let nu = clamp(dot(normalize(ray), F.sun), -1.0, 1.0);
    let phase = mix(hg(nu, 0.74), hg(nu, -0.32), 0.19);
    let orders = vec4f(phase, 0.56 * hg(nu, 0.49), 0.36 * hg(nu, 0.21), 0.24 / (4.0 * PI));
    return Lighting(day, orders, smoothstep(0.56, 0.99, nu));
}
fn incident(ray: vec3f) -> Lighting {
    return on_ray(daylight(),ray);
}
fn indirect_water(p: vec3f, cloud: bool) -> vec2f {
    let span = light_span(transport, p, cloud, repeat_);
    let y = (p.y - span.x) / span.y;
    if (y >= 1.0 || weather_rate(cloud) == 0.0) { return vec2f(1.0); }
    let uv = light_uv(p.xz);
    let slant = uv + sun_slope() * ((light_pivot(span)-p.y) / SKY_PERIOD);
    let count = f32(textureDimensions(transport).z);
    let h = (light_index(saturate(y),span) * (count - 1.0 - f32(F.planet)) + 0.5) / count;
    let sun = textureSampleLevel(transport, repeat_, vec3f(slant, h), 0.0).xy;
    let sky = textureSampleLevel(transport, repeat_, vec3f(uv, h), 0.0).zw;
    let value = select(vec2f(sun.y, sky.y), vec2f(sun.x, sky.x), cloud);
    return mix(vec2f(1.0), value, vec2f(light_weight(slant), light_weight(uv)));
}
// m = density, ground visibility, solar optical depth and sky optical depth.
fn scatter_light(L: Lighting, m: vec4f, p: vec3f) -> vec3f {
    let f = saturate(p.y / max(1.0, max(F.fog_top, F.cloud_base + F.cloud_depth)));
    let sun = mix(L.day.beam, L.day.upper, f);
    let tau = max(m.z, 0.0);
    let local = exp(-tau);
    var indirect = indirect_water(p, true) * indirect_water(p, false);
    if (F.planet != 0u) {
        let span = light_span(transport,p,true,repeat_);
        let uv = light_uv(p.xz + sun_slope() * (light_pivot(span)-p.y));
        indirect.x = mix(exp(-tau * 0.34), indirect.x, light_weight(uv));
    }
    let powder = 1.0 - exp(-235.0 * m.x);
    let multiple = F.scatter * (0.38 + 0.62 * powder);
    let paths = vec4f(local, exp(-0.52 * tau), indirect.x, sqrt(indirect.x));
    let beams = vec4f(m.y, mix(m.y, 1.0, 0.06), mix(m.y, 1.0, 0.15), mix(m.y, 1.0, 0.32));
    let orders = vec4f(mix(0.65 + 0.42 * powder, 1.0, L.back), vec3f(multiple));
    let ambient = L.day.diffuse * (0.125 + 0.55 * exp(-0.81 * m.w) + 0.32 * multiple * indirect.y)
                + L.day.ground * (0.19 + 0.18 * multiple) * exp(-0.22 * m.w);
    return ambient + sun * dot(paths * beams, L.phase * orders);
}
