// Continue the local integral past its radial end. Work in km for the
// quadratic and in metres for optical depth. Both paths read the same state.
// The distant light approximation follows the projected cloud band. The
// local cache takes over smoothly as a receiver enters its footprint.
fn planet_shadow(rel: vec3f, high: f32, mu: f32) -> f32 {
    let local = weather_shadow(rel);
    if (F.planet == 0u || F.cloud_density == 0.0 || mu < 0.0 || (F.flags & NO_SHADOWS) != 0u) { return local; }
    let p = weather_point(rel);
    let layer = light_span(opacity,p,true,repeat_);
    let uv = light_uv(p.xz + sun_slope() * (layer.x + 0.5 * layer.y - p.y));
    let reach = 1.0 - smoothstep(0.78 * WEATHER_RANGE, WEATHER_RANGE, length(rel));
    let weight = select(0.0, reach * light_weight(uv), weather_on());
    if (weight >= 1.0) { return local; }
    let point = rel - F.middle;
    let level = F.cloud_base + air_column(normalize(point)).a;
    let start = max(high * 1000.0, level);
    let span = level + F.cloud_depth - start;
    if (span <= 0.0) { return local; }
    let t = (start + 0.38 * span - high * 1000.0) / max(0.1, mu);
    let sigma = globe_sample(point + F.sun * t, start + 0.38 * span,
                             max(65.0, length(rel) / F.focal), vec2f(F.cloud_density, 0.0)).x;
    return local * exp(-sigma * 0.52 * span / max(0.14, mu) * (1.0 - weight));
}

fn beyond_weather(at: vec2f, z: f32) -> vec4f {
    let clear = vec4f(0.0, 0.0, 0.0, 1.0);
    let ray = ray_of(at);
    let distance = z * length(ray) * 0.001;
    let join = WEATHER_RANGE * 0.001;
    if (distance <= join || F.cloud_density + F.fog_density <= 0.0) { return clear; }
    let view = normalize(ray);
    let centre = F.middle * 0.001;
    let b = dot(view, centre);
    let top = (max(F.cloud_base + F.cloud_depth, F.fog_top) + 2300.0) * 0.001;
    let low = min(F.cloud_base, F.fog_top - F.fog_depth) * 0.001;
    let outer = b*b + (top - F.high) * (2.0 * SEA + top + F.high);
    if (outer <= 0.0) { return clear; }
    var start = max(join, b - sqrt(outer));
    var stop = min(distance, b + sqrt(outer));
    let inner = b*b + (low - F.high) * (2.0 * SEA + low + F.high);
    if (inner > 0.0) {
        let root = sqrt(inner);
        if (start < b - root) { stop = min(stop, b - root); }
        else { start = max(start, b + root); }
    }
    if (stop <= start) { return clear; }
    let rates = vec2f(F.cloud_density, F.fog_density);
    let coarse = smoothstep(110.0, 2100.0, start);
    // Resolve the same small eddies on both sides of the local boundary.
    // Gradually filter them out over tens of kilometres of additional travel.
    let distant_lod = smoothstep(34.0, 160.0, start);
    let budget = mix(mix(68.0, 48.0, distant_lod), 24.0, coarse) / F.weather_step;
    let step_km = mix(0.064, 0.19, distant_lod) + 0.27*coarse;
    let count = u32(clamp(ceil((stop-start) / (step_km * min(1.0, F.weather_step))), 8.0, budget));
    let ds = (stop - start) / f32(count);
    let mu = dot(-normalize(F.middle), view);
    let phase = horizon_phase(view);
    var radiance = vec3f(0.0);
    var depth = 0.0;
    var trans = 1.0;
    for (var j = 0u; j < count; j++) {
        let t = start + ds * (0.5 + f32(j));
        let point = (t * view - centre) * 1000.0;
        let h = height_after(F.high, mu, t);
        let footprint = max(max(t * 1000.0 / F.focal, ds * 210.0), 170.0 * smoothstep(36.0, 270.0, t));
        let up = normalize(point);
        let air = air_column(up);
        let phase_point = point - cross(F.world_drift,up);
        // Clip the step to each vertical support. A subpixel bank still
        // contributes its physical thickness when a step spans the entire bank.
        let dy = max(0.001, abs(dot(view,up)) * ds * 1000.0);
        let bottom = air.a + vec2f(F.cloud_base,F.fog_top-F.fog_depth);
        let lo = max(bottom, vec2f(h*1000.0-0.5*dy));
        let hi = min(bottom+vec2f(F.cloud_depth,F.fog_depth), vec2f(h*1000.0+0.5*dy));
        let factor = saturate((hi-lo) / dy);
        if (all(factor == vec2f(0.0))) { continue; }
        let level = 0.5*(lo+hi);
        var sigma = vec2f(0.0);
        if (factor.x > 0.0) {
            sigma.x = factor.x * globe_density(up, phase_point, level.x, air, air.a, footprint, vec2f(rates.x,0.0), footprint >= 170.0).x;
        }
        if (factor.y > 0.0) {
            sigma.y = factor.y * globe_density(up, phase_point, level.y, air, air.a, footprint, vec2f(0.0,rates.y), footprint >= 170.0).y;
        }
        let tau = (sigma.x + sigma.y) * ds * 1000.0;
        if (tau < 0.00001) { continue; }
        let power = 1.0 - exp(-tau);
        let w = trans * power;
        radiance += w * horizon_source(point,h,up,view,phase,sigma,rates,footprint,coarse);
        depth += w * t;
        trans *= 1.0 - power;
        if (trans < 0.003) { break; }
    }
    if (trans >= 0.99999) { return clear; }
    let uv = at / vec2f(F.width, F.height);
    let visible = 1.0 - trans;
    let fogged = through_haze(radiance / visible, uv, depth / visible);
    return vec4f(visible * fogged, trans);
}

fn on_planet(background: vec3f, at: vec2f, z: f32) -> vec3f {
    if (F.planet == 0u) { return in_fog(background, at, z); }
    let near = weather_result(vec3f(0.0), at, z);
    if (near.a < 0.001) { return near.rgb; }
    let far = beyond_weather(at, z);
    if (F.weather_debug == 1u) { return vec3f(near.a * far.a); }
    if (F.weather_debug == 2u) { return near.rgb + near.a * far.rgb; }
    var loss = vec3f(0.0);
    if (weather_on()) {
        loss = lost_in_shadow(at / vec2f(F.width, F.height), length(ray_of(at)) * z * 0.001);
    }
    return near.rgb + near.a * max(vec3f(0.0), far.rgb + background * far.a - loss);
}
