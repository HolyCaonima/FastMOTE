// A spherical LOD, in km. Use Cartesian coordinates to keep the poles and the
// date line seamless. Its coarse fronts are independent of the local simulation.
fn orbital_cover(p: vec3f, footprint: f32) -> vec2f {
    let broad = textureSampleLevel(global_noise, repeat_, p / 10700.0, 0.0);
    let bent = p + (broad.gbr - 0.5) * 780.0;
    let band = textureSampleLevel(global_noise, repeat_, bent / 3600.0, 0.0);
    let curls = bent + (band.gar - 0.5) * 97.0;
    let cells = textureSampleLevel(global_noise, repeat_, curls / 890.0, log2(max(1.0, footprint * 0.14)));
    let fine = textureSampleLevel(global_noise, repeat_, curls / 189.0, log2(max(1.0, footprint * 0.65)));
    let amount = dot(vec4f(broad.r, band.r, cells.r, fine.r), vec4f(0.35, 0.30, 0.22, 0.13));
    let front = 0.8 - F.shell.x * 0.55;
    let detail = textureSampleLevel(global_noise, repeat_, curls / 41.0, log2(max(1.0, footprint * 3.1)));
    let small = (detail.r + detail.b - 1.0) * (1.0 - smoothstep(0.1, 3.0, footprint));
    let depth = smoothstep(front - 0.075, front + 0.14, amount + 0.12 * (cells.g - 0.5) + 0.18 * small);
    return vec2f(depth, saturate(mix(cells.b, fine.g, 0.45) + 0.63 * small));
}

fn on_planet(background: vec3f, at: vec2f, z: f32) -> vec3f {
    let local = in_fog(background, at, z);
    if (F.shell.z <= 0.0 || F.shell.w < 2.0) { return local; }
    let ray = ray_of(at);
    let view = normalize(ray);
    let centre = F.middle * 0.001;
    let b = dot(view, centre);
    let c = F.shell.w * (2.0 * (SEA + F.shell.y) + F.shell.w);
    let disc = b * b - c;
    if (b <= 0.0 || disc <= 0.0) { return local; }
    let t = c / (b + sqrt(disc));
    let lod = max(smoothstep(10.0, 22.5, F.shell.w), smoothstep(11.0, 25.0, t) * smoothstep(2.0, 10.0, F.shell.w));
    if (lod <= 0.0) { return local; }
    let surface = z * length(ray) * 0.001;
    let reach = smoothstep(-0.38, 0.38, surface - t);
    let point = view * t - centre;
    let n = normalize(point);
    let mu = dot(n, F.sun);
    let cosine = dot(n, -view);
    let layer = orbital_cover(point - F.shell_wind, t / F.focal);
    let tau = layer.x * F.shell.z / max(0.32, cosine);
    let visible = reach * (1.0 - exp(-tau)) * smoothstep(0.01, 0.24, cosine);
    // Apply slant transmittance from the cloud out to space. Retain the
    // atmosphere already accumulated along the actual sightline to the ground.
    let sunlight = SUN_POWER * sun_through(F.shell.y, mu);
    let albedo = 0.53 + 0.22 * layer.x + 0.23 * layer.y;
    let direct = sunlight * (max(mu, 0.0) * albedo / PI);
    let incoming = direct + SUN_POWER * many_at(F.shell.y, mu) + NIGHT;
    let left = sun_through(F.shell.y, cosine);
    let sky = SUN_POWER * many_at(F.shell.y, mu) * (1.0 - left);
    return mix(local, mix(background, incoming * left + sky, visible), lod);
}
