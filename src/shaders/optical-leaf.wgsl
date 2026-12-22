// A single residual leaf for all condensed water. Freeze only the
// climate over the short slab. Resolve terrain, warp, erosion and the
// optical profile at their own positions. Never march both banks twice.
fn residual_slab(rel: vec3f, diff: vec3f, rise: f32, width: f32) -> vec2f {
    let support = chord_support(rel,diff);
    if (support==0u) { return vec2f(0.0); }
    let air = air_column(normalize(rel-F.middle));
    let mist = (support&MIST_BIT)!=0u;
    let rates = vec2f(select(0.0,F.cloud_density,(support&CLOUD_BIT)!=0u),select(0.0,F.fog_density,mist));
    let stride = select(19.0,11.0,mist)*clamp(F.weather_step,0.74,1.25);
    let extent = length(diff);
    // A finite query has an outer error controller. Give it a single
    // independent trial. With two internal midpoints a whole and both
    // halves can read exactly the same locations and report zero error.
    let samples = select(1.0,clamp(ceil(extent/stride),1.0,8.0),width<0.0);
    let footprint = select(width,0.32*extent/samples,width<0.0);
    var water_ = vec2f(0.0);
    for (var j=0u; j<u32(samples); j++) {
        let point = rel+diff*((f32(j)+0.5)/samples-0.5);
        let p = weather_point(point);
        let n = normalize(point-F.middle);
        let land = globe_land(p.xz,air.a);
        water_ += globe_layers(n,local_phase(point,n),p.y,abs(rise)/samples,air,land,footprint,rates,false);
    }
    return water_/samples;
}

// The same entry point drives the raster pass and offscreen probes.
// Negative z identifies a procedurally resolved interval.
fn water_interval(rel: vec3f, diff: vec3f, rise: f32, width: f32, tolerance: f32) -> vec4f {
    var chord = vec4f(0.0,0.0,-1.0,0.0);
    if (width<0.0 || width<=0.05*tree_size(water_level(rel,diff))) {
        chord = bounded_water(rel,diff,3u,tolerance);
    }
    if (chord.z>=0.0) { return chord; }
    return vec4f(residual_slab(rel,diff,rise,width),-1.0,0.0);
}

fn camera_water(rel: vec3f, diff: vec3f, rise: f32) -> vec4f {
    return water_interval(rel,diff,rise,-1.0,0.00018*F.weather_step);
}
