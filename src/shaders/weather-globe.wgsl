// Earth-fixed definition used by the shadow, froxel, distant, orbital and
// reference passes. 'phase' is world position minus drift. All short-period
// terms wrap on a divisor of 65536 m, so the eye can supply precise residuals.
fn globe_noise(p: vec3f, lod: f32) -> vec4f {
    return textureSampleLevel(grain, repeat_, p, clamp(lod, 0.0, 6.0));
}
fn air_column(n: vec3f) -> vec4f {
    return textureSampleLevel(world, repeat_, n, 0.0);
}
fn terrain_datum(air: vec4f) -> f32 { return air.a; }

fn globe_density(n: vec3f, phase: vec3f, altitude: f32, air: vec4f, land: f32,
                 footprint: f32, rates: vec2f, coarse: bool) -> vec2f {
    let mist = (altitude - land - (F.fog_top - F.fog_depth)) / F.fog_depth;
    let settled = 1.0 - smoothstep(0.0, 450.0, F.cloud_base);
    let base = F.cloud_base + mix(terrain_datum(air), land, settled);
    let height = (altitude - base) / F.cloud_depth;
    let in_cloud = rates.x > 0.0 && height > 0.0 && height < 1.0;
    let in_mist = rates.y > 0.0 && mist > 0.0 && mist < 1.0;
    if (!in_cloud && !in_mist) { return vec2f(0.0); }
    let weather = (n * 6371000.0 - cross(F.world_drift, n)) / 1048576.0;
    let front = globe_noise(weather, 0.0);
    let curl = (front.gba - 0.5) * 0.18;
    let band = globe_noise(weather * 4.0 + curl, log2(max(1.0, footprint / 2048.0)));
    let local = globe_noise(phase / 65536.0 + 0.059 * (band.agr - 0.5), log2(max(1.0, footprint / 512.0)));
    let cell = globe_noise(phase / 16384.0 + (local.agr - 0.5) * 0.087, log2(max(1.0, footprint / 128.0)));
    let unresolved = smoothstep(1200.0, 13000.0, footprint);
    let moist = 0.38 * (air.r + air.g - 0.51) + 0.28 * (air.g - 0.12)
              + (1.0 - 0.8*unresolved) * (0.27 * (front.r - 0.5) + 0.23 * (band.r - 0.5)
              + 0.21 * (local.r - 0.5) + 0.22 * (cell.r - 0.5));
    var sigma = vec2f(0.0);
    if (in_cloud) {
        let build = saturate(moist * 1.9 + F.coverage * 1.05 - 0.03);
        let bottom = clamp(0.04 + 0.14 * (1.0 - build) + 0.07 * (air.b - 0.5) - 0.07 * air.g, 0.01, 0.26);
        let roof = mix(0.48 + 0.16 * build, 0.31 + 0.69 * smoothstep(0.12, 0.88, build), F.convection);
        let h = (height - bottom) / max(0.08, roof - bottom);
        if (h > 0.0 && h < 1.0 && build > 0.025) {
            let profile = smoothstep(0.0, 0.13, h) * (1.0 - smoothstep(0.58, 1.0, h));
            let drift = cross(F.spin, n);
            let shear = drift * inverseSqrt(max(1.0, dot(drift, drift))) * F.shear * (0.5 - height);
            let q = (phase + shear) / 4096.0 + (cell.gba - 0.5) * 0.16;
            let lod = log2(max(1.0, footprint / 32.0));
            let a = globe_noise(q, lod);
            let shape = mix(a.r, max(a.g, 0.85 * a.b), 0.23 + 0.49 * F.convection);
            var edge = shape - 0.445 + 0.61 * (build - 0.49) - 0.42 * (1.0 - profile);
            if (!coarse && footprint < 170.0 && edge > -0.18 && edge < 0.4) {
                let fine = globe_noise(q * 4.0 + (a.gba - 0.5) * 0.14 - n * (0.003 * F.weather_time), lod + 0.15);
                edge += (0.41 * fine.r + 0.59 * fine.g - 0.46) * 0.42 * (1.0 - smoothstep(34.0, 170.0, footprint));
                if (footprint < 34.0 && abs(edge) < 0.22) {
                    let erosion = globe_noise(q * 16.0 + (fine.gba - 0.5) * 0.23, lod + 0.5);
                    edge += (erosion.r + erosion.b - 1.0) * 0.14 * (1.0 - smoothstep(6.0, 34.0, footprint));
                }
            }
            // Unresolved puffs tend towards their coverage at orbital footprints.
            let coverage = smoothstep(0.19, 0.79, build + 0.32 * (local.g - 0.5));
            let body = mix(smoothstep(-0.045, 0.23, edge), coverage * 0.32, smoothstep(150.0, 1100.0, footprint));
            sigma.x = rates.x * profile * body;
        }
    }
    if (in_mist) {
        let pool = smoothstep(0.0, 0.2, mist) * (1.0 - smoothstep(0.34, 0.92, mist));
        let q = phase / 1024.0 + (local.gba - 0.5) * 0.115;
        let a = globe_noise(q, log2(max(1.0, footprint / 8.0)));
        let cold = saturate(0.73 - air.b + 0.49 * air.g + 0.22 * (1.0 - max(0.0, dot(F.sun,n))));
        let moisture = 0.69 * a.r + 0.31 * a.g + moist + 0.19 * cold;
        var threads = 0.0;
        if (!coarse && footprint < 14.0) {
            let b = globe_noise(phase / 128.0 + a.gba * 0.23 - n * (0.008 * F.weather_time), footprint / 7.0);
            threads = (b.r + b.g - 0.95) * 0.15;
        }
        sigma.y = rates.y * pool * (0.026 + 0.8 * smoothstep(0.43, 0.88, moisture + threads));
    }
    return sigma;
}
