// Both integrators must approach the same incident radiance at the radial
// boundary. Changing only the path lengths leaves a visible ring from above.
fn horizon_source(point: vec3f, h: f32, up: vec3f, view: vec3f, phase: f32, sigma: vec2f,
                  rates: vec2f, footprint: f32, coarse: f32, air: vec4f, band: vec4f) -> vec3f {
    let sun = dot(up, F.sun);
    let direct = SUN_POWER * sun_through(h, sun);
    let sky = SUN_POWER * many_at(h, sun) + NIGHT;
    let rise = max(0.0, sun);
    let albedo = 0.48 + 0.37 * (1.0 - exp(-sigma.x * 360.0));
    var visibility = exp(-sigma.x * 85.0);
    if (sun > 0.0 && coarse < 1.0) {
        let d = min(420.0, F.cloud_depth * 0.22 / max(sun, 0.22));
        // The projected column already has a climate fit. The solar
        // chord is shorter than its finest sample spacing. The wind,
        // altitude and billows still follow the light.
        let at = point+F.sun*(0.5*d);
        let n = normalize(at);
        let wind = cross(F.world_drift,n);
        let shadow = globe_interval(n,at-wind,h*1000.0+0.5*sun*d,abs(sun*d),
                                    air,air.a,footprint,rates,true,band,true);
        visibility *= exp(-d * (shadow.x + shadow.y) * (1.0 - coarse));
    }
    let surface = max(0.0, dot(-view, up));
    // Keep directional occlusion on the sunlit roof. Broad, higher orders
    // survive in shadow. Unresolved orbital footprints retain their mean.
    let fraction = sigma.x / max(1e-8, sigma.x + sigma.y);
    let roof = mix(1.0, 0.54 * F.scatter + 0.68 * visibility, fraction * (1.0 - coarse));
    let scatter = mix(phase * visibility + F.scatter * (0.037 + 0.058 * visibility),
                      albedo * rise * roof / PI + 0.015 * phase, smoothstep(0.0, 0.62, surface));
    return direct * scatter + sky * (0.8 + 0.35 * F.scatter);
}
fn horizon_phase(view: vec3f) -> f32 {
    let nu = clamp(dot(view, F.sun), -1.0, 1.0);
    return 0.036 / pow(max(0.09, 1.49 - 1.4 * nu), 1.5) + 0.012;
}
