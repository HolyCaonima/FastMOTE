// Earth-fixed definition used by the shadow, froxel, distant, orbital and
// reference passes. 'phase' is world position minus drift. All short-period
// terms wrap on a divisor of 65536 m, so the eye can supply precise residuals.
fn terrain_datum(air: vec4f) -> f32 { return air.a; }

fn globe_density(n: vec3f, phase: vec3f, altitude: f32, air: vec4f, land: f32,
                 footprint: f32, rates: vec2f, coarse: bool) -> vec2f {
    return globe_layers(n,phase,altitude,0.0,air,land,footprint,rates,coarse);
}

// Integrate the envelope with frozen noise and climate coefficients.
// The point-density and reference paths keep their original transfer law.
fn globe_layers(n: vec3f, phase: vec3f, altitude: f32, span: f32,
                air: vec4f, land: f32,
                footprint: f32, rates: vec2f, coarse: bool) -> vec2f {
    return globe_interval(n,phase,altitude,span,air,land,footprint,rates,coarse,vec4f(0.0),false);
}

fn globe_interval(n: vec3f, phase: vec3f, altitude: f32, span: f32, air: vec4f, land: f32,
                  footprint: f32, rates: vec2f, coarse: bool, shared_band: vec4f, fitted: bool) -> vec2f {
    let widths = span/vec2f(F.cloud_depth,F.fog_depth);
    let mist = (altitude - land - (F.fog_top - F.fog_depth)) / F.fog_depth;
    let settled = 1.0 - smoothstep(0.0, 450.0, F.cloud_base);
    let base = F.cloud_base + mix(terrain_datum(air), land, settled);
    let height = (altitude - base) / F.cloud_depth;
    // Evaluate the widest possible profile before the dependent noise reads.
    // The bottom cannot go below 1%, even at full saturation.
    let ceiling = mix(0.64, 1.0, F.convection);
    let in_cloud = rates.x > 0.0 && height+0.5*widths.x > 0.01 && height-0.5*widths.x < ceiling;
    let in_mist = rates.y > 0.0 && mist+0.5*widths.y > 0.0 && mist-0.5*widths.y < 1.0;
    if (!in_cloud && !in_mist) { return vec2f(0.0); }
    var band = shared_band;
    if (!fitted) { band = band_column(n,footprint); }
    let local = globe_noise(phase / 65536.0 + 0.059 * (band.xyz - 0.5), log2(max(1.0, footprint / 512.0)));
    let cell = globe_noise(phase / 16384.0 + (local.agr - 0.5) * 0.087, log2(max(1.0, footprint / 128.0)));
    let unresolved = smoothstep(1200.0, 13000.0, footprint);
    let moist = 0.38 * (air.r + air.g - 0.51) + 0.28 * (air.g - 0.12)
              + (1.0 - 0.8*unresolved) * (band.w
              + 0.21 * (local.r - 0.5) + 0.22 * (cell.r - 0.5));
    var sigma = vec2f(0.0);
    if (in_cloud) {
        let build = saturate(moist * 1.9 + F.coverage * 1.05 - 0.03);
        let bottom = clamp(0.04 + 0.14 * (1.0 - build) + 0.07 * (air.b - 0.5) - 0.07 * air.g, 0.01, 0.26);
        let roof = mix(0.48 + 0.16 * build, 0.31 + 0.69 * smoothstep(0.12, 0.88, build), F.convection);
        let extent = max(0.08, roof - bottom);
        let h = (height-bottom)/extent;
        let width = widths.x/extent;
        let profile = bank_mean(h,width,CLOUD_SHAPE);
        if (profile>0.0 && build>0.025) {
            // Above the largest resolved footprint only the coverage
            // term survives. Its support still follows the full profile.
            let coverage = smoothstep(0.19, 0.79, build + 0.32 * (local.g - 0.5));
            var body = profile * coverage * 0.32;
            if (footprint < 1100.0) {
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
                var shaped = 0.0;
                let full = edge+0.42*(1.0-profile);
                if (width==0.0) {
                    shaped = profile*smoothstep(-0.045,0.23,edge);
                } else if (full>=0.65) {
                    shaped = profile;
                } else if (full> -0.045) {
                    shaped = gated_cloud(h,width,profile,full);
                }
                body = mix(shaped,body,smoothstep(150.0,1100.0,footprint));
            }
            sigma.x = rates.x * body;
        }
    }
    if (in_mist) {
        let pool = bank_mean(mist,widths.y,MIST_SHAPE);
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
