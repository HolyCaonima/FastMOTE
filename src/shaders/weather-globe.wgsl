// Earth-fixed definition used by the shadow, froxel, distant, orbital and
// reference passes. 'phase' is world position minus drift. All short-period
// terms wrap on a divisor of 65536 m, so the eye can supply precise residuals.
fn terrain_datum(air: vec4f) -> f32 { return air.a; }

fn globe_density(n: vec3f, phase: vec3f, altitude: f32, air: vec4f, land: f32,
                 footprint: f32, rates: vec2f, coarse: bool) -> vec2f {
    return globe_layers(n,phase,altitude,0.0,air,land,footprint,rates,coarse);
}

// The column follows the wind. Its supply is shared from base to top.
// The periods below are texture repeats, not the diameter of a lobe.
fn cloud_bank(n: vec3f, foot: vec3f, height: f32, span: f32, footprint: f32,
              build: f32, bottom: f32, group: f32, coarse: bool) -> f32 {
    let tower = F.convection;
    let sheet = 0.48 + 0.16*build;
    let unresolved = smoothstep(150.0,1100.0,footprint);
    var distant = 0.0;
    if (unresolved>0.0) {
        let coverage = smoothstep(0.19,0.79,build + 0.32*(group-0.5));
        let depth = mix(sheet,0.31+0.69*smoothstep(0.12,0.88,build),tower)-bottom;
        distant = 0.27*coverage*bank_mean((height-bottom)/depth,span/depth,CLOUD_SHAPE);
        if (unresolved>=1.0) { return distant; }
    }

    // A kilometre-scale updraught can feed several neighbouring lobes.
    let root = globe_noise(foot/8192.0, log2(max(1.0,footprint/64.0)));
    let supply = 0.78*(root.r-0.5) + 0.32*(root.g-0.48) + 0.10*(root.b-0.48);
    let pulse = sin(6.2831853*root.r + 0.035*F.weather_time);
    let lift = smoothstep(0.22,0.65,build+supply+0.045*pulse);
    let top = mix(sheet,0.42+0.58*lift,tower);
    let depth = max(0.08,top-bottom);
    let h = (height-bottom)/depth;
    let width = span/depth;
    let profile = bank_mean(h,width,CLOUD_SHAPE);
    var body = 0.0;
    if (profile>0.0) {
        // Let the crown lean downwind. Short waves disturb the surface,
        // never the coordinates of the parent updraught.
        let drift = cross(F.spin,n);
        let shear = drift*inverseSqrt(max(1.0,dot(drift,drift))) * F.shear * (0.5-height);
        let q = (foot + shear + n*((height-bottom)*F.cloud_depth-65.0*lift*tower))/4096.0;
        let lod = log2(max(1.0,footprint/32.0));
        let cap = globe_noise(q,lod);
        let rise = n*(0.00075*tower*F.weather_time);
        let child = globe_noise(q*2.0+0.31-rise,lod+0.35);
        let roll = 0.52*(cap.g-0.48)+0.20*(cap.b-0.48)+0.28*(child.g-0.48);
        let crown = mix(0.32*cap.r+0.68*child.r-0.5,roll,tower);
        let parent = build-0.37 + supply*mix(0.4,0.72,tower);
        let taper = tower*smoothstep(0.32,0.96,h)*(0.32-0.12*lift);
        var edge = 0.09 + 1.48*parent + 1.02*crown + 0.46*(cap.r-0.5) - taper;

        // Keep erosion in a band around the surface. A fully occupied core
        // and a clear gap must survive even the strongest detail setting.
        if (!coarse && F.cloud_detail>0.0 && footprint<170.0 && abs(edge-0.12)<0.30) {
            let rim = 1.0-smoothstep(0.10,0.30,abs(edge-0.12));
            let motion = n*(0.002*F.weather_time);
            let fine = globe_noise(q*4.0 + (cap.gba-0.5)*0.038 - motion,lod+0.15);
            var detail = (0.29*fine.r+0.48*fine.g+0.23*fine.b-0.49)*0.52;
            if (footprint<34.0) {
                let wisp = globe_noise(q*16.0 + (fine.gba-0.5)*0.06 - motion*3.0,lod+0.5);
                detail += (wisp.r+wisp.b-0.98)*0.14*(1.0-smoothstep(6.0,34.0,footprint));
            }
            edge += F.cloud_detail*rim*detail*(1.0-smoothstep(34.0,170.0,footprint));
        }
        if (edge>=0.23+CLOUD_RIM) { body = profile; }
        else if (edge> -0.045) { body = gated_cloud(h,width,profile,edge); }
    }
    return mix(body,distant,unresolved);
}

// Return moisture and the regional noise channels for shading the banks.
// Mist keeps its own altitude, including where the two layers overlap.
fn weather_region(phase: vec3f, air: vec4f, band: vec4f, footprint: f32) -> vec4f {
    let local = globe_noise(phase / 65536.0 + 0.059 * (band.xyz - 0.5), log2(max(1.0, footprint / 512.0)));
    let cell = globe_noise(phase / 16384.0 + (local.agr - 0.5) * 0.087, log2(max(1.0, footprint / 128.0)));
    let unresolved = smoothstep(1200.0, 13000.0, footprint);
    let moist = 0.38 * (air.r + air.g - 0.51) + 0.28 * (air.g - 0.12)
              + (1.0 - 0.8*unresolved) * (band.w
              + 0.21 * (local.r - 0.5) + 0.22 * (cell.r - 0.5));
    return vec4f(moist,local.gba);
}

// Integrate the envelope with frozen noise and climate coefficients.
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
    var sigma = vec2f(0.0);
    if (in_cloud) {
        // Project onto fixed shells for lift and moisture. Their 768 m
        // separation decorrelates the octaves. Neither follows the eye
        // or moves through the noise when the whole bank descends.
        let foot = phase - n*(altitude-2048.0);
        let local = weather_region(foot+n*768.0,air,band,footprint);
        let build = saturate(local.r * 1.9 + F.coverage * 1.05 - 0.03);
        if (build>0.025) {
            let bottom = clamp(0.04 + 0.14 * (1.0 - build) + 0.07 * (air.b - 0.5) - 0.07 * air.g, 0.01, 0.26);
            sigma.x = rates.x * cloud_bank(n,foot,height,widths.x,footprint,build,bottom,local.g,coarse);
        }
    }
    if (in_mist) {
        let local = weather_region(phase,air,band,footprint);
        let pool = bank_mean(mist,widths.y,MIST_SHAPE);
        let q = phase / 1024.0 + (local.gba - 0.5) * 0.115;
        let a = globe_noise(q, log2(max(1.0, footprint / 8.0)));
        let cold = saturate(0.73 - air.b + 0.49 * air.g + 0.22 * (1.0 - max(0.0, dot(F.sun,n))));
        let moisture = 0.69 * a.r + 0.31 * a.g + local.r + 0.19 * cold;
        var threads = 0.0;
        if (!coarse && footprint < 14.0) {
            let b = globe_noise(phase / 128.0 + a.gba * 0.23 - n * (0.008 * F.weather_time), footprint / 7.0);
            threads = (b.r + b.g - 0.95) * 0.15;
        }
        sigma.y = rates.y * pool * (0.026 + 0.8 * smoothstep(0.43, 0.88, moisture + threads));
    }
    return sigma;
}
