// Replace the start of the deep shadow with the density already resolved
// on the view ray. Only the unvisited tail comes from the deep map.
fn contact_tau(p: vec3f, distance: f32, sigma: f32) -> f32 {
    let cached = water_tau(p, false);
    if (F.planet == 0u) { return valley_contact(p, distance, cached); }
    let missing = missing_sun(p);
    let traced = extend_sun(p, cached, missing);
    if (F.weather_step > 1.0 || F.weather_sun.y < 0.0 || cached > 8.0 || distance >= 1536.0 || missing >= 1.0) {
        return traced;
    }
    // Grow the intervals towards the light before handing back to the cache.
    let land = light_span(opacity,p,false,repeat_).x + F.fog_depth - F.fog_top;
    let base = F.cloud_base + min(0.0, land);
    let cloud = smoothstep(base - 50.0, base, p.y) * smoothstep(0.0, 65.0, p.y - land - F.fog_top);
    // At grazing angles a single depth plane may cover nearly a
    // kilometre along the light. Replace roughly half of that interval
    // with the existing contact samples before trusting the cache.
    let domain = light_span(opacity,p,true,repeat_);
    let knots = f32(textureDimensions(opacity).z-2u-PLUME_PLANES);
    let y = saturate((p.y-domain.x)/domain.y);
    let u = light_index(y,domain);
    let a = light_height(max(0.0,u-0.5/knots),domain);
    let b = light_height(min(1.0,u+0.5/knots),domain);
    let plane = (b-a)*domain.y;
    let slant = plane/max(0.105,F.weather_sun.y);
    let reach = min(180.0,F.cloud_depth*0.18);
    let extension = 1.0-smoothstep(0.15,0.35,F.weather_sun.y);
    let end = mix(min(36.0, F.fog_depth * 0.22),
                  mix(reach,clamp(0.5*slant,reach,2.5*reach),extension),cloud);
    let count = select(2u,4u,F.weather_step<0.8)+u32(ceil(max(0.0,end-180.0)/75.0));
    var start = 0.095 * end;
    var tau = sigma * start;
    // The nearest interval shares its query with camera chords. Use the
    // tighter end bound for total solar transmission, including both banks.
    let path = F.sun*start;
    let mid = globe_rel(p)+0.5*path;
    let resolved = resident_water(mid,path,0u);
    if (resolved.z>=0.0) { tau = (resolved.x+resolved.y)*start; }
    for (var i = 1u; i <= count; i++) {
        let r = f32(i) / f32(count);
        let stop = end * (0.095 + 0.905 * r * (0.6 + 0.4 * r));
        let at = p+F.weather_sun*(0.5*(start+stop));
        let rel = globe_rel(at);
        let n = normalize(rel-F.middle);
        let air = air_column(n);
        let d = globe_layers(n,local_phase(rel,n),at.y,abs(F.weather_sun.y)*(stop-start),
                             air,globe_land(at.xz,air.a),0.15*(stop-start),vec2f(F.cloud_density,F.fog_density),false);
        tau += (d.x + d.y) * (stop - start);
        start = stop;
    }
    let weight = (1.0 - smoothstep(1100.0, 1536.0, distance)) * (1.0 - smoothstep(5.0, 8.0, cached));
    return mix(traced, tau + water_tau(p + F.weather_sun * end, false), weight * (1.0 - missing));
}
