// Outside the two light projections, integrate a short column of the
// same material. Its vertical profile is still analytic. Keep cloud and
// mist separate so each can fill just its missing share of the cache.
struct WaterColumns {
    cloud : vec2f,
    mist : vec2f,
}
fn sky_columns(point: vec3f, h: f32, up: vec3f, sigma: vec2f, rates: vec2f,
               footprint: f32, coarse: f32, air: vec4f, land: f32, band: vec4f) -> WaterColumns {
    let datum = mix(land,air.a,smoothstep(0.0,450.0,F.cloud_base));
    let ceiling = datum+F.cloud_base+F.cloud_depth*mix(0.64,1.0,F.convection);
    let depth = select(vec2f(0.0),max(vec2f(0.0),vec2f(ceiling,land+F.fog_top)-h),rates>vec2f(0.0));
    let mu = dot(up,F.sun);
    let start = min(depth,vec2f(55.0,15.0));
    var sky = sigma*start;
    var sun = sky;
    if (coarse<1.0) {
        // Evaluate the column above the event and one chord towards the
        // sun. A short first segment retains the resolved local density.
        let reach = max(depth.x,depth.y);
        let above = min(reach,600.0);
        let vertical = min(above,40.0);
        let centre = 0.5*(above+vertical);
        let tail = globe_interval(up,point+up*centre-cross(F.world_drift,up),h+centre,above-vertical,
                                  air,land,footprint,rates,true,band,true);
        let overhead = vertical*sigma+(above-vertical)*tail;
        sky = mix(overhead,sky,coarse);
        if (mu> -0.05) {
            let end = min(680.0,reach/max(0.1,mu));
            let first = min(55.0,end);
            let t = 0.5*(end+first);
            let at = point+F.sun*t;
            let n = normalize(at);
            let shadow = globe_interval(n,at-cross(F.world_drift,n),h+mu*t,abs(mu)*(end-first),
                                        air,land,footprint,rates,true,band,true);
            sun = mix(sun,first*sigma+(end-first)*shadow,(1.0-coarse)*smoothstep(-0.05,0.0,mu));
        }
    }
    return WaterColumns(vec2f(sun.x,sky.x),vec2f(sun.y,sky.y));
}

fn distant_light(c: WaterColumns, soot: f32) -> WaterLight {
    return WaterLight(c.cloud+c.mist+vec2f(soot,0.0),column_energy(c.cloud,true)*column_energy(c.mist,false));
}
