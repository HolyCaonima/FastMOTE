//! uses light fog-grid optical-profile weather-space weather-page-grid weather-dictionary weather-detail weather-pages weather-cube weather-virtual weather-globe optical-shell optical-sun weather-local weather-density weather-shadow weather-contact weather-tree weather-find optical-polynomial optical-water optical-leaf weather-query optical-contact
// Read-only validation of the live climate, coordinate transforms, relief and smoke.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var world : texture_3d<f32>;
@group(0) @binding(13) var<uniform> page_table : array<vec4i,PAGE_SLOTS>;
@group(0) @binding(4) var climate : texture_2d<f32>;
@group(0) @binding(5) var smoke : texture_3d<f32>;
@group(0) @binding(6) var<storage, read> points : array<vec4f>;
@group(0) @binding(7) var<storage, read_write> results : array<vec4f>;
@group(0) @binding(8) var fog : texture_3d<f32>;
@group(0) @binding(9) var opacity : texture_3d<f32>;
@group(0) @binding(10) var<storage, read> weather_nodes : array<MediumNode>;
@group(0) @binding(11) var medium_atlas : texture_3d<f32>;
@group(0) @binding(14) var<storage,read> envelopes : array<OpticalBounds>;
@group(0) @binding(12) var linear_ : sampler;

// Follow the real child links from a root. Independently sample the live
// field, including the smoke texture before any occupancy rejection.
@compute @workgroup_size(64)
fn spatial(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    let u = vec3f(unit(hash(3u*i)),unit(hash(3u*i+1u)),unit(hash(3u*i+2u)));
    let v = u*2.0-1.0;
    let index = i%16u;
    var rel = v * (6.75 * tree_size(min(index,14u)));
    if (index == 15u && F.plume > 0.0) {
        let q = F.smoke_site + (u-SMOKE_ORIGIN)*SMOKE_SIZE;
        rel = q.x*F.weather_east - q.y*normalize(F.middle) + q.z*F.weather_north;
    }
    let p = weather_point(rel);
    let exact_ = planet_media(p,0.0);
    let uv = SMOKE_ORIGIN + (weather_vector(rel)-F.smoke_site)/SMOKE_SIZE;
    var expected = u32(exact_.x>0.0) + 2u*u32(exact_.y>0.0);
    if (F.plume > 0.0 && all(uv >= vec3f(0.0)) && all(uv <= vec3f(1.0)) &&
        textureSampleLevel(smoke,linear_,uv,0.0).a > 0.0001) { expected |= SMOKE_BIT; }
    let found = tree_find(rel,0u,TREE_LEVELS-1u);
    let support = tree_support(rel,3u) & tree_support(rel,5u);
    var failure = expected & ~(found.y & support);
    if (found.x == NO_CHILD || found.x >= arrayLength(&weather_nodes)) { failure |= 8u; }
    else {
        let level = found.x / 4096u;
        let s = tree_size(level);
        let coord = (rel-tree_origin(level,s))/s;
        if (any(coord<vec3f(0.0)) || any(coord>=vec3f(16.0)) ||
            tree_id(vec3u(coord),level)!=found.x) { failure |= 16u; }
    }
    let delta = abs(tree_water(p,0.0)-exact_);
    results[i] = vec4f(f32(failure),f32(expected),f32(found.y),delta.x+delta.y);
}

@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if (i >= arrayLength(&points)) { return; }
    let v = points[i];
    let n = normalize(v.xyz);
    let air = air_column(n);
    let point = n * (6371000.0 + v.w);
    let tangent = weather_vector(point + F.middle);
    let p = vec3f(tangent.x, v.w, tangent.z);
    let sigma = globe_density(n, point - cross(F.world_drift,n), v.w, air, air.a, 48.0,
                              vec2f(F.cloud_density, F.fog_density), true);
    let local = planet_water(p, 48.0, true, true);
    let size = textureDimensions(smoke);
    let cell = vec3u(i % size.x, i / size.x % size.y, i / (size.x*size.y) % size.z);
    results[3u*i] = air;
    results[3u*i+1u] = vec4f(sigma.x, local, globe_land(tangent.xz, air.a), sigma.y);
    let pixels = textureDimensions(fog);
    let xy = vec2u(i % pixels.x, i / pixels.x % pixels.y);
    let t = textureLoad(fog, vec3u(xy, 11u), 0).a;
    let flow = textureLoad(smoke, cell, 0);
    results[3u*i+2u] = vec4f(t,flow.yzw);
}

// Fixed cloud receivers across four levels. Integrate towards the sun every
// two metres, independently of the sheared cache and its local correction.
@compute @workgroup_size(8, 8)
fn sunlight(@builtin(global_invocation_id) id: vec3u) {
    let xz = (vec2f(id.xy) - 31.5) * 32.0;
    let datum = air_column(normalize(globe_rel(vec3f(xz.x, F.fog_origin.y, xz.y)) - F.middle)).a;
    let y = datum + F.cloud_base + (0.2 + 0.15 * f32(id.z)) * F.cloud_depth;
    let p = vec3f(xz.x, y, xz.y);
    let density = water(p, 0.0);
    let i = id.x + 64u * (id.y + 64u * id.z);
    results[i] = vec4f(0.0);
    if (density < 0.0001 || F.weather_sun.y <= 0.0) { return; }
    let distance = length(p - F.fog_origin);
    let top = F.cloud_base + F.cloud_depth + EARTH_CEILING;
    var tau = 0.0;
    for (var d = 1.0; p.y + d * F.weather_sun.y < top && tau < 12.0; d += 2.0) {
        tau += 2.0 * water(p + d * F.weather_sun, 0.0);
    }
    results[i] = vec4f(density, exp(-tau), exp(-water_tau(p, false)), exp(-contact_tau(p, distance, density)));
}

// All 48 raster slabs on 256 camera rays, before surface clipping.
// The reference samples live material directly with no tree, profile
// averaging, or assumption that height varies linearly along the ray.
@compute @workgroup_size(64)
fn chords(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    let slab = i/256u;
    let uv = (vec2f(f32(i%16u),f32((i/16u)%16u))+0.5)/16.0;
    let ray = ray_of(uv*vec2f(F.width,F.height));
    let a = fog_edge(slab);
    let b = fog_edge(slab+1u);
    let mid = ray*(0.5*(a+b));
    let diff = ray*(b-a);
    let chord = camera_water(mid,diff,weather_vector(diff).y);
    let metres = length(diff);
    var sigma = 0.0;
    for (var k=0u; k<96u; k++) {
        let p = weather_point(mid+diff*((f32(k)+0.5)/96.0-0.5));
        let d = planet_media(p,0.0);
        sigma += d.x+d.y;
    }
    results[i] = vec4f(metres*(chord.x+chord.y),metres*sigma/96.0,chord.z,chord.w);
}

// Count the strict coarse candidates on the real knot grid. This probe
// ignores opaque depth so that a ridge cannot hide an unsafe acceptance.
@compute @workgroup_size(64)
fn long_chords(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    let knot = i/256u;
    let uv = (vec2f(f32(i%16u),f32((i/16u)%16u))+0.5)/16.0;
    let ray = ray_of(uv*vec2f(F.width,F.height));
    let a = far_edge(knot);
    let b = min(far_edge(knot+1u),WEATHER_RANGE/length(ray));
    results[i]=vec4f(0.0);
    if (b<=a) { return; }
    let mid = ray*(0.5*(a+b));
    let diff = ray*(b-a);
    let candidate = coarse_chord(mid,diff,water_level(mid,diff),0.00018*F.weather_step,3u);
    var mass = 0.0;
    for (var k=0u; k<96u; k++) {
        let p = weather_point(mid+diff*((f32(k)+0.5)/96.0-0.5));
        let d = planet_media(p,0.0);
        mass += d.x+d.y;
    }
    let metres = length(diff);
    results[i] = vec4f(metres*(candidate.x+candidate.y),metres*mass/96.0,
                       f32(candidate.z>=0.0),f32(chord_support(mid,diff)!=0u));
}

// A separate experiment for the light that lies outside the local map.
// Compare the shell response and the old projected point to a dense
// ray at fixed spatial footprint. No fitted shell in the reference.
@compute @workgroup_size(8,8)
fn distant_sun(@builtin(global_invocation_id) id: vec3u) {
    // Keep the 76.8 km square, resolving more of the dry-season gaps.
    let i = id.x+96u*(id.y+96u*id.z);
    let xz = (vec2f(id.xy)-47.5)*800.0;
    let up = normalize(globe_rel(vec3f(xz.x,0.0,xz.y))-F.middle);
    let mu = dot(up,F.sun);
    let h = air_column(up).a;
    let point = (PAGE_RADIUS+h)*up;
    let width = select(select(65.0,280.0,id.z==1u),1400.0,id.z==2u);
    let actual = outside_tau(point,h,mu,width);
    let rates = vec2f(F.cloud_density,0.0);
    let old_h = h+F.cloud_base+0.38*F.cloud_depth;
    let old_p = point+F.sun*((old_h-h)/max(0.1,mu));
    let n = normalize(old_p);
    let air = air_column(n);
    let old = globe_density(n,old_p-cross(F.world_drift,n),old_h,air,air.a,width,rates,true);
    let projected = old.x*0.52*F.cloud_depth/max(0.14,mu);
    let top = F.cloud_base+F.cloud_depth+EARTH_CEILING;
    let r = PAGE_RADIUS+h;
    let b = r*mu;
    let step = (sqrt(b*b+(top-h)*(2.0*PAGE_RADIUS+h+top))-b)/512.0;
    var tau = 0.0;
    for (var j=0u; j<512u; j++) {
        let p = point+F.sun*step*(f32(j)+0.5);
        let u = normalize(p);
        let state = air_column(u);
        let y = length(p)-PAGE_RADIUS;
        tau += step*globe_density(u,p-cross(F.world_drift,u),y,state,state.a,width,rates,true).x;
    }
    results[i] = vec4f(exp(-tau),exp(-actual),exp(-projected),width);
}

// Test the regional height bounds and the outward solar root separately
// from extinction. Otherwise a missed interval might happen to be dry.
@compute @workgroup_size(32)
fn columns(@builtin(global_invocation_id) id: vec3u) {
    let a = points[2u*id.x];
    let b = points[2u*id.x+1u];
    let bounds_ = column_bounds(a.xy,a.zw,b.x,b.y);
    let distance = outward_distance(a.x,b.z*(PAGE_RADIUS+a.x),b.w);
    results[id.x] = vec4f(bounds_,distance,0.0);
}

// Free directions and finite receivers, independent of screen coverage.
// A second component reports each visible branch before attenuation.
@compute @workgroup_size(32)
fn paths(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x*4u;
    let p = points[i];
    let d = points[i+1u];
    let controls = points[i+3u];
    let ray = optical_ray(p.xyz,p.w,d.xyz);
    let rates = controls.xy;
    let extent = vec2f(0.0,d.w);
    let arcs = path_branches(ray,extent,active_heights(rates));
    let tau = path_tau(ray,extent,controls.z,rates);
    var stable = exp(-tau);
    if (controls.w>0.0) {
        // The radial lines pass through the centre. Their signed impact
        // is exact even when p has lost tens of metres to quantisation.
        let fixed = anchored_ray(vec3f(0.0),d.xyz,controls.w);
        stable = exp(-path_tau(fixed,extent,controls.z,rates));
    }
    results[id.x] = vec4f(exp(-tau),max(0.0,arcs.y-arcs.x),max(0.0,arcs.w-arcs.z),stable);
}

// Direct point samples at the requested footprint. Bypass the octree,
// slab support tests, fitted optical profile and adaptive subdivision.
@compute @workgroup_size(64)
fn finite_water(@builtin(global_invocation_id) id: vec3u) {
    let a = points[2u*id.x];
    let b = points[2u*id.x+1u];
    let dir = normalize(b.xyz);
    let step = (b.w-a.w)/1024.0;
    var tau = 0.0;
    for (var i=0u; i<1024u; i++) {
        let point = a.xyz+dir*(a.w+(f32(i)+0.5)*step);
        let sigma = planet_media(weather_point(point),4.0);
        tau += (sigma.x+sigma.y)*step;
    }
    results[id.x] = vec4f(exp(-tau));
}
