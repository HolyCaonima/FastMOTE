// Visibility is the source-free form of the orbital integral. A finite
// receiver can stop in either half of a shell. Empty transit costs no taps.
fn path_tau(ray: OpticalRay, extent: vec2f, width: f32, rates: vec2f) -> f32 {
    let heights = active_heights(rates);
    let arcs = path_branches(ray,extent,heights);
    return visible_tau(ray,path_windows(arcs),heights,width,rates);
}

// A receiver on the lit hemisphere sees only the outward branch. The
// positive intersection uses the product of the roots even at sunrise.
fn outward_distance(h: f32, b: f32, level: f32) -> f32 {
    let rise = max(0.0,level-h)*(2.0*PAGE_RADIUS+level+h);
    return rise/max(0.001,sqrt(b*b+rise)+b);
}

fn solar_tau(point: vec3f, h: f32, mu: f32, width: f32, rates: vec2f) -> f32 {
    let heights = active_heights(rates);
    let b = mu*(PAGE_RADIUS+h);
    let start = outward_distance(h,b,heights.x);
    let end = outward_distance(h,b,heights.y+EARTH_CEILING);
    if (end<=start) { return 0.0; }
    let span = end-start;
    let count = ceil(span/PATH_WINDOW);
    let windows = PathWindows(vec2f(start),vec2f(span/count),u32(count),u32(count));
    return visible_tau(OpticalRay(point,F.sun,0.0,b,h),windows,heights,width,rates);
}

fn visible_tau(ray: OpticalRay, windows: PathWindows, heights: vec2f, width: f32, rates: vec2f) -> f32 {
    let detail = min(1.0,F.weather_step);
    var tau = 0.0;
    for (var index=0u; index<windows.count; index++) {
        let fit = fit_shell(ray,path_window(windows,index),heights);
        let length_m = fit.range_.y-fit.range_.x;
        if (length_m<=0.0) { continue; }
        let mid = 0.5*(fit.range_.x+fit.range_.y);
        let up = normalize(ray.origin+ray.dir*mid);
        let grazing = (1.0-smoothstep(0.18,0.52,abs(dot(up,ray.dir))))*
                      (1.0-smoothstep(280.0,1100.0,width));
        // The analytic profile handles a steep crossing. Transverse
        // detail and errors in the inherited column shorten a chord.
        let stride = max(mix(550.0,205.0,grazing),1.05*width)*detail/(1.0+fit.residual);
        let work = clamp(length_m/stride,1.0+smoothstep(1500.0,2200.0,width),8.0*(1.0+3.0*grazing)/detail);
        let count = u32(ceil(work));
        for (var j=0u; j<count; j++) {
            let a = f32(j)/work;
            let b = min(1.0,f32(j+1u)/work);
            let v = path_sample(ray,fit,0.5*(a+b),b-a,width,rates,true);
            tau += (v.sigma.x+v.sigma.y)*((b-a)*length_m);
            if (tau>9.0) { return tau; }
        }
    }
    return tau;
}

fn outside_tau(point: vec3f, h: f32, mu: f32, footprint: f32) -> f32 {
    if (mu<=0.0 || F.cloud_density<=0.0) { return 0.0; }
    return solar_tau(point,h,mu,footprint,vec2f(F.cloud_density,0.0));
}
