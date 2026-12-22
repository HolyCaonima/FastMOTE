//! uses optical-profile weather-space weather-page-grid weather-dictionary weather-detail weather-pages weather-cube weather-virtual weather-globe weather-local weather-density weather-tree weather-find optical-polynomial optical-water
// WHY: build two deep opacity maps in the moving weather frame. The same optical
// depth shades the terrain and the two banks. Each column follows a sun ray. A
// second pair of columns points vertically for approximate sky occlusion.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var optical : texture_storage_3d<rgba16float, write>;
@group(0) @binding(4) var climate : texture_2d<f32>;
@group(0) @binding(5) var world : texture_3d<f32>;
@group(0) @binding(7) var<uniform> page_table : array<vec4i,PAGE_SLOTS>;
@group(0) @binding(6) var<storage, read> weather_nodes : array<MediumNode>;

@group(0) @binding(8) var medium_atlas : texture_3d<f32>;
@group(0) @binding(9) var<storage,read> envelopes : array<OpticalBounds>;

// Along a vertical column only the fast 3D coefficients vary appreciably.
// Share its angular climate and band. A slanted sun still queries the
// actual directional field, including where the projected column leaves it.
struct ColumnFit {
    air: vec4f,
    band: vec4f,
}

fn shadow_water(p: vec3f, step: vec3f, cloud: bool, fit: ColumnFit, vertical: bool) -> f32 {
    if (F.planet != 0u) {
        let rel = globe_rel(p);
        let delta = globe_rel(p+0.5*step)-globe_rel(p-0.5*step);
        let mask = select(MIST_BIT,CLOUD_BIT,cloud);
        if ((chord_support(rel,delta)&mask)==0u) { return 0.0; }
        let q = resident_water(rel,delta,mask);
        if (q.z>=0.0) { return select(q.y,q.x,cloud); }
        if (vertical) {
            let n = normalize(rel-F.middle);
            let land = globe_land(p.xz,fit.air.a);
            let rates = select(vec2f(0.0,F.fog_density),vec2f(F.cloud_density,0.0),cloud);
            let v = globe_interval(n,local_phase(rel,n),p.y,step.y,fit.air,land,1.0,rates,true,fit.band,true);
            return v.x+v.y;
        }
        return planet_interval(p,abs(step.y),1.0,cloud,true);
    }
    return water_at(p,1.0,cloud,true);
}

fn column(xz: vec2f, span: vec4f, f: f32, cloud: bool, count: f32, fit: ColumnFit) -> vec2f {
    if (weather_rate(cloud) <= 0.0) { return vec2f(0.0); }
    let a = light_height(f,span);
    let b = light_height(f+1.0/count,span);
    let y = span.x+0.5*(a+b)*span.y;
    let along = xz+sun_slope()*(y-light_pivot(span));
    // At sunset consecutive levels in a sun column can be hundreds of metres
    // apart. Integrating at just their centres stamps horizontal bands into
    // the lit face. Subdivide this path only, never the near-vertical one.
    let dz = span.y*(b-a);
    let reach = dz / max(F.weather_sun.y, 0.105);
    let taps = u32(clamp(ceil(reach / select(65.0, 170.0, cloud)), 1.0, 5.0));
    let stride = vec3f(sun_slope().x, 1.0, sun_slope().y) * dz;
    var sun = 0.0;
    for (var j = 0u; j < taps; j++) {
        let at = vec3f(along.x, y, along.y) + stride * ((f32(j) + 0.5) / f32(taps) - 0.5);
        sun += shadow_water(at,stride/f32(taps),cloud,fit,false);
    }
    let sky = shadow_water(vec3f(xz.x, y, xz.y),vec3f(0.0,dz,0.0),cloud,fit,true);
    return vec2f(sun * reach / f32(taps), sky * dz);
}

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(optical);
    if (any(id.xy >= size.xy)) { return; }
    let uv = (vec2f(id.xy) + 0.5) / vec2f(size.xy);
    let xz = (uv - select(0.0, 0.5, F.planet != 0u)) * SKY_PERIOD + light_origin();
    var land = 0.0;
    var datum = 0.0;
    var fit: ColumnFit;
    if (F.planet != 0u) {
        let n = normalize(globe_rel(vec3f(xz.x,0.0,xz.y))-F.middle);
        fit = ColumnFit(air_column(n),weather_band(n*PAGE_RADIUS-cross(F.world_drift,n),1.0));
        land = globe_land(xz,fit.air.a);
        datum = unpack2x16float(pack2x16float(air_column(-normalize(F.middle)).aa)).x;
        textureStore(optical,vec3u(id.xy,size.z-1u),vec4f(land,datum,0.0,0.0));
    }
    let high = light_domain(true,land,datum);
    let low = light_domain(false,land,datum);
    let first = F.planet*PLUME_PLANES;
    let count = f32(size.z - 1u - F.planet - first);
    var tau = vec4f(0.0);
    textureStore(optical, vec3u(id.xy, first+u32(count)), tau);
    for (var i = i32(count) - 1; i >= 0; i--) {
        let f = f32(i)/count;
        let cloud = column(xz, high, f, true, count, fit);
        let mist = column(xz, low, f, false, count, fit);
        tau += vec4f(cloud.r, mist.r, cloud.g, mist.g);
        textureStore(optical, vec3u(id.xy, first+u32(i)), tau);
    }
}
