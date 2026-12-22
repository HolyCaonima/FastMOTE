// Extend the same water interval beyond the local charts in metres.
// Only the atmosphere table takes kilometres.
fn planet_shadow(rel: vec3f, high: f32, mu: f32) -> f32 {
    var rates = vec2f(F.cloud_density,F.fog_density);
    if (F.planet==0u) { return weather_shadow(rel); }
    if (mu<=0.0 || (F.flags & NO_SHADOWS)!=0u) { return 1.0; }
    var tau = plume_tau(rel);
    if (all(rates==vec2f(0.0))) { return exp(-tau); }
    if (weather_on()) {
        let p = weather_point(rel);
        let reach = 1.0-smoothstep(0.78*WEATHER_RANGE,WEATHER_RANGE,length(rel));
        // opacity_at already weights each layer by its map coverage.
        // Complete only that layer's missing depth on the spherical path.
        tau += reach*water_tau(p,false);
        let cloud = light_span(opacity,p,true,repeat_);
        let mist = light_span(opacity,p,false,repeat_);
        let uv = light_uv(p.xz+sun_slope()*(light_pivot(cloud)-p.y));
        let fog_uv = light_uv(p.xz+sun_slope()*(light_pivot(mist)-p.y));
        rates *= 1.0-reach*vec2f(light_weight(uv),light_weight(fog_uv));
        if (all(rates==vec2f(0.0)) || tau>9.0) { return exp(-tau); }
    }
    tau += solar_tau(rel-F.middle,high*1000.0,mu,max(65.0,length(rel)/F.focal),rates);
    return exp(-tau);
}
