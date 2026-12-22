// Extend the same water interval beyond the local charts in metres.
// Only the atmosphere table takes kilometres.
fn planet_shadow(rel: vec3f, high: f32, mu: f32) -> f32 {
    var rates = vec2f(F.cloud_density,F.fog_density);
    if (F.planet==0u) { return weather_shadow(rel); }
    if (all(rates==vec2f(0.0)) || mu<=0.0 || (F.flags & NO_SHADOWS)!=0u) { return 1.0; }
    var tau = 0.0;
    if (weather_on()) {
        let p = weather_point(rel);
        let reach = 1.0-smoothstep(0.78*WEATHER_RANGE,WEATHER_RANGE,length(rel));
        // opacity_at already weights each layer by its map coverage.
        // Complete only that layer's missing depth on the spherical path.
        tau = reach*water_tau(p,false);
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

fn beyond_weather(at: vec2f, z: f32, inverse: f32) -> vec4f {
    let clear = vec4f(0.0, 0.0, 0.0, 1.0);
    let ray = ray_of(at);
    let distance = z*length(ray);
    if (distance<=WEATHER_RANGE || F.cloud_density+F.fog_density<=0.0) { return clear; }
    let view = normalize(ray);
    let pixel = camera_line(at,ray);
    var line = OpticalRay(-F.middle,view,0.0,-pixel.w,F.high*1000.0);
    if (F.high>200.0) { line = anchored_ray(pixel.xyz,view,pixel.w); }
    let rates = vec2f(F.cloud_density,F.fog_density);
    let heights = active_heights(rates);
    // Express the reciprocal splat depth directly in the local frame.
    // At lunar distances forming absolute metres first loses 32 m.
    var end = distance;
    if (line.offset!=0.0) {
        end = 2.0*PAGE_RADIUS;
        if (inverse>0.0) { end = fma(-line.offset,inverse,length(ray))/inverse; }
    }
    let arcs = local_branches(line,vec2f(WEATHER_RANGE-line.offset,end),heights);
    if (arcs.x>=arcs.y && arcs.z>=arcs.w) { return clear; }
    let mu = dot(-normalize(F.middle),view);
    let phase = horizon_phase(view);
    var address: AirAddress;
    var local: vec4f;
    if (radial_air()) {
        address = air_address(view,pixel,dot(F.sun,-normalize(F.middle)));
    } else {
        local = haze_address(at/vec2f(F.width,F.height),mu);
    }
    var response = clear;
    let windows = path_windows(arcs);
    for (var index=0u; index<windows.count; index++) {
        let fit = fit_shell(line,path_window(windows,index),heights);
        let span = fit.range_.y-fit.range_.x;
        if (span<=0.0) { continue; }
        let start = fit.range_.x+line.offset;
        let footprint_m = start/F.focal;
        let coarse = smoothstep(110000.0,2100000.0,start);
        let distant_lod = smoothstep(34000.0,160000.0,start);
        let detail = 1.0-smoothstep(8.0,28.0,footprint_m);
        // A page boundary should not renew a full ray's work budget.
        // Keep a floor for lateral changes on a long grazing path.
        let arc = select(arcs.xy,arcs.zw,index>=windows.split);
        let visits = max(1.0,(arc.y-arc.x)/PATH_WINDOW);
        let taps = mix(mix(64.0+98.0*detail,48.0,distant_lod),24.0,coarse);
        let budget = max(9.0,taps/(0.4+0.6*visits))/F.weather_step;
        let step_m = min(6.0+1.6*footprint_m,64.0+126.0*distant_lod+340.0*coarse+420.0*smoothstep(4200.0,12000.0,footprint_m));
        // Once the footprint covers the smallest billows, integrate a
        // wider profile. Preserve the narrow intervals at the join.
        let stretch = 1.0+0.35*smoothstep(400.0,900.0,footprint_m);
        let work = clamp(span/(stretch*step_m*min(1.0,F.weather_step)),2.0,budget);
        let count = u32(ceil(work));
        for (var j=0u; j<count; j++) {
            let a = f32(j)/work;
            let b = min(1.0,f32(j+1u)/work);
            let centre = 0.5*(a+b);
            let ds = (b-a)*span;
            let t = start+centre*span;
            let footprint = max(t/F.focal,170.0*smoothstep(36000.0,270000.0,t));
            let v = path_sample(line,fit,centre,b-a,footprint,rates,footprint>=170.0);
            let tau = (v.sigma.x+v.sigma.y)*ds;
            if (tau<0.00001) { continue; }
            let source = horizon_source(v.point,v.height*0.001,v.up,view,phase,v.sigma,rates,footprint,coarse,v.air,v.band);
            let shift = ds*(optical_centre(tau)-0.5);
            let event = (t+shift)*0.001;
            var incident = vec3f(0.0);
            if (radial_air()) {
                let event_h = (v.height+shift*dot(view,v.up))*0.001;
                let axial = -(fit.range_.x+centre*span+shift)*0.001;
                let prefix = radial_prefix(address,event_h,select(address.eye-event,axial,line.offset!=0.0));
                incident = source*prefix.left+prefix.light;
            } else {
                incident = haze_at(source,local,event);
            }
            response = add_segment(response,tau,incident);
            if (response.a<0.003) { return response; }
        }
    }
    return response;
}

fn on_planet(background: vec3f, at: vec2f, z: f32, inverse: f32, near: vec4f) -> vec3f {
    if (F.planet == 0u) { return in_fog(background, at, z); }
    if (near.a < 0.001) { return near.rgb; }
    let far = beyond_weather(at,z,inverse);
    if (F.weather_debug == 1u) { return vec3f(near.a * far.a); }
    if (F.weather_debug == 2u) { return near.rgb + near.a * far.rgb; }
    var loss = vec3f(0.0);
    if (weather_on()) {
        loss = lost_in_shadow(at / vec2f(F.width, F.height), length(ray_of(at)) * z * 0.001);
    }
    return near.rgb + near.a * max(vec3f(0.0), far.rgb + background * far.a - loss);
}
