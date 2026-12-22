// A single extinction law for sun, sky, view and the dense reference. Larger
// billows come from positive cellular lobes. Erosion carves out their undersides.
fn weather_noise(p: vec3f, lod: f32) -> vec4f {
    return textureSampleLevel(grain, repeat_, p, max(lod, 0.0));
}

fn bank_at(p: vec3f, footprint: f32, cloud: bool, coarse: bool) -> f32 {
    let span = weather_span(cloud);
    let rate = select(F.fog_density, F.cloud_density, cloud);
    let y = (p.y - span.x) / span.y;
    if (rate <= 0.0 || y <= 0.0 || y >= 1.0) { return 0.0; }
    let air = textureSampleLevel(climate, repeat_, p.xz / SKY_PERIOD, 0.0);
    let period = select(MIST_PERIOD, SKY_PERIOD, cloud);
    let scale = 4.0 / period;
    let column = weather_noise(vec3f(p.x / period + 0.245, 0.31, p.z / period + 0.097), 0.0);
    let humidity = 0.55 * column.r + 0.45 * (air.r + air.g) + 0.12 * (column.g - 0.5);
    let cover = select(0.63 + 0.12 * air.a, F.coverage, cloud);
    let build = saturate(0.48 + 1.15 * (humidity - 0.50) + 1.05 * (cover - 0.5)
                         + 0.52 * (air.g - 0.12) + 0.10 * air.b);
    if (build <= 0.002) { return 0.0; }

    let tower = select(0.62, F.convection, cloud);
    // Cool humid updrafts have a lower condensation level. Scud peels off
    // under the deeper banks as their moisture is drawn down the slope.
    let base = 0.015 + 0.15 * (1.0 - build) + 0.12 * column.b - 0.08 * air.b - 0.09 * air.a;
    let bottom = select(0.0, clamp(base, 0.0, 0.26), cloud);
    let updraft = smoothstep(0.17, 0.95, build + 0.12 * air.b);
    let roof = mix(0.45 + 0.16 * build, 0.26 + 0.74 * updraft, tower);
    let top = select(0.46 + 0.43 * build + 0.11 * air.b, roof, cloud);
    if (y >= top || y <= bottom) { return 0.0; }
    let h = (y - bottom) / (top - bottom);
    let profile = smoothstep(0.0, 0.115, h) * (1.0 - smoothstep(0.60, 1.0, h));
    let shear = vec3f(F.wind_axis.x, 0.0, F.wind_axis.y) * (F.shear * scale);
    let bend = (column.gb - 0.5) * 0.072;
    let vscale = select(0.215, max(0.13, span.y * scale) * mix(1.9, 0.96, tower), cloud);
    let q = vec3f(p.x * scale + bend.x, y * vscale + 0.26 - 0.046 * air.b, p.z * scale + bend.y);
    let lod = log2(max(footprint * scale * 128.0, 1.0));
    let main_ = weather_noise(q + shear * (0.4 - y), lod);
    let lobes = mix(main_.g, max(main_.g, main_.b * 0.82), 0.55 * tower);
    let cells = mix(main_.r, lobes, mix(0.25, 0.69, tower));
    let threshold = select(0.39, 0.41 + 0.094 * tower, cloud) + (0.54 - cover) * 0.38;
    let foundation = 0.48 * (build - 0.55) - (1.0 - profile) * 0.46;
    var edge = cells + foundation - threshold;
    if (edge < -0.19) { return 0.0; }
    if (!coarse && lod < 2.9) {
        let curl = (main_.gba - 0.5) * 0.13;
        let growth = vec3f(0.0, -F.weather_time * 0.0026 - 0.045 * sin(F.weather_time * 0.054) * air.b, 0.0);
        let fine = weather_noise(q * 3.0 + curl + shear * (1.25 - y) + growth, lod + 0.16);
        let erosion = mix(fine.r, 0.77 * fine.g + 0.23 * fine.b, 0.72);
        let hard = 1.0 - smoothstep(0.01, 0.24, edge);
        edge += (erosion - 0.49) * (0.23 + 0.35 * hard) * (1.0 - smoothstep(1.3, 2.9, lod));
        if (lod < 1.35 && abs(edge) < 0.20) {
            let wisp = weather_noise(q * 11.0 + (fine.gba - 0.5) * 0.25 + shear * 8.0 + growth * 3.0, lod + 0.56);
            edge += (wisp.r + wisp.g - 1.0) * 0.14 * (1.0 - smoothstep(0.14, 1.35, lod));
        }
    }
    let density = smoothstep(-0.045, select(0.30, 0.225, cloud), edge);
    let pool = select(0.07 * build * (1.0 - h) + 0.08 * air.a, 0.0, cloud);
    return rate * profile * (density + pool);
}

// An optional pale plume. The source is stationary in the terrain chart while
// the turbulence travels with the wind. A rising, spreading cross section uses
// the low bank's support so the same slab bounds and deep maps still apply.
fn smoke_at(p: vec3f, footprint: f32) -> f32 {
    let h = (p.y - F.fog_top) / F.fog_depth + 0.77;
    if (h <= 0.0 || h >= 0.77) { return 0.0; }
    let d = (fract((p.xz + F.weather_drift - F.vent) / SKY_PERIOD + 0.5) - 0.5) * SKY_PERIOD;
    let downwind = dot(d, F.wind_axis);
    if (downwind < -48.0 || downwind > 960.0) { return 0.0; }
    let age = saturate(downwind / 960.0);
    let crosswind = dot(d, vec2f(-F.wind_axis.y, F.wind_axis.x));
    let width = 14.0 + 98.0 * age;
    if (abs(crosswind) > 3.5 * width) { return 0.0; }
    let q = vec3f(p.x, p.y * 2.0 - F.weather_time * 2.5, p.z) / 512.0;
    let lod = log2(max(1.0, footprint * 0.10));
    let a = weather_noise(q, lod);
    let b = weather_noise(q * 3.0 + 0.18 * a.gba, lod + 0.5);
    let meander = (a.r - 0.5) * width + 0.58 * width * sin(age * 14.3 + a.g);
    let centre = 0.055 + 0.49 * sqrt(age) + (a.b - 0.5) * (0.06 + age * 0.20);
    let r = vec2f((crosswind - meander) / width, (h - centre) / (0.043 + 0.19 * age));
    let twist = smoothstep(0.23, 0.64, 0.52 * a.g + 0.26 * b.r + 0.22 * b.g);
    let mask = smoothstep(-36.0, 14.0, downwind) * (1.0 - smoothstep(0.54, 0.77, h));
    return F.plume * mask * exp(-dot(r, r)) * (1.0 - age) * (0.12 + twist);
}

fn water_at(p: vec3f, footprint: f32, cloud: bool, coarse: bool) -> f32 {
    if (F.planet != 0u) { return planet_water(p, footprint, cloud, coarse); }
    var sigma = bank_at(p, footprint, cloud, coarse);
    if (!cloud && F.plume > 0.0) { sigma += smoke_at(p, footprint); }
    return sigma;
}

fn valley_water(p: vec3f, footprint: f32) -> f32 {
    let sigma = bank_at(p, footprint, false, false) + bank_at(p, footprint, true, false);
    if (F.plume > 0.0) { return sigma + smoke_at(p, footprint); }
    return sigma;
}

fn water(p: vec3f, footprint: f32) -> f32 {
    if (F.planet != 0u) {
        let sigma = planet_media(p,footprint);
        return sigma.x + sigma.y;
    }
    return valley_water(p, footprint);
}
