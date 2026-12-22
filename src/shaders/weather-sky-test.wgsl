//! uses light chart air sky sky-view
// Verify the angular cache against per-ray integration at directions
// between texels. Exercise grazing rays and the solar forward peak.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var through : texture_2d<f32>;
@group(0) @binding(2) var many : texture_2d<f32>;
@group(0) @binding(3) var added : texture_3d<f32>;
@group(0) @binding(4) var left_ : texture_3d<f32>;
@group(0) @binding(5) var level_ : sampler;
@group(0) @binding(6) var<storage,read_write> output : array<vec4f>;

@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let sun = dot(normalize(-F.middle),F.sun);
    let r = unit(hash(id.x));
    let phi = unit(hash(id.x+4096u))*2.0*PI;
    var mu = mix(horizon_cosine(),1.0,r*r);
    var nu = mu*sun+cos(phi)*sqrt(max(0.0,(1.0-mu*mu)*(1.0-sun*sun)));
    if (id.x%32u==0u) { mu = sun; nu = 1.0; }
    let original = air_along(F.high,mu,sun,nu,0.0,in_air(F.high,mu).y,20u,NO_GLOW,1);
    let sample_ = sky_lookup(mu,nu);
    let a = abs(original.light-sample_.light);
    let b = abs(original.left-sample_.left);
    output[id.x] = vec4f(max(max(a.x,a.y),a.z),max(max(b.x,b.y),b.z),mu,nu);
}

// Test both sides of tangent rays and heights between the cache planes.
// A dense optical prefix in distance space never reads the radial atlas.
@compute @workgroup_size(64)
fn radial(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    let sun = dot(normalize(-F.middle),F.sun);
    let r = unit(hash(i));
    let height = AIR_FLOOR*r*r;
    let d = unit(hash(i+4096u));
    let limb = i%4u<2u;
    let floor_ = select(0.0,height*d,limb);
    let v = select(SEA*d*d,0.0,limb);
    let q = v*v-floor_*(2.0*SEA+floor_);
    let eye = sqrt(q+F.high*(2.0*SEA+F.high));
    let mu = clamp(-eye/(SEA+F.high),-1.0,1.0);
    let phi = unit(hash(i+8192u))*2.0*PI;
    let impact = sqrt(max(0.0,SEA*SEA-q));
    let lateral = cos(phi)*sqrt(max(0.0,1.0-sun*sun))*impact;
    let nu = clamp(mu*sun+lateral/(SEA+F.high),-1.0,1.0);
    let projected = (sun*impact*impact+eye*lateral)/(SEA+F.high);
    let end = select(1.0,-1.0,i%4u==0u)*sqrt(max(0.0,q+height*(2.0*SEA+height)));
    // Start the dense reference at entry, without a long vacuum prefix.
    let top = min(AIR,F.high);
    let start = sqrt(q+top*(2.0*SEA+top));
    let truth = air_along(top,-start/(SEA+top),(projected-start*nu)/(SEA+top),nu,
                          0.0,start-end,96u,NO_GLOW,-1);
    let fit = radial_prefix(air_coordinates(eye,q,nu,sun,projected),height,end);
    let a = abs(truth.light-fit.light);
    let b = abs(truth.left-fit.left);
    output[i] = vec4f(max(max(a.x,a.y),a.z),max(max(b.x,b.y),b.z),height,nu);
}

// Exercise the actual screen grid between texels and between knots.
// Bias endpoints towards sea level, where dust varies most rapidly.
@compute @workgroup_size(64)
fn local_air(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    let xy = vec2f(f32(i%64u),f32(i/64u));
    let uv = (xy+vec2f(unit(hash(i)),unit(hash(i+4096u))))/64.0;
    let view = normalize(ray_of(uv*vec2f(F.width,F.height)));
    let up = -normalize(F.middle);
    let mu = dot(view,up);
    let nu = dot(view,F.sun);
    let sea = to_sea(F.high,mu);
    let end = select(min(F.haze_far,max(32.0,-mu*(SEA+F.high)+130.0)),sea,sea>0.0);
    let x = unit(hash(i+8192u));
    let distance = end*(1.0-x*x);
    let truth = air_along(F.high,mu,dot(up,F.sun),nu,0.0,distance,96u,NO_GLOW,-1);
    let rgb = through_haze(vec3f(0.0),uv,distance);
    let trans = through_haze(vec3f(1.0),uv,distance)-rgb;
    let a = abs(truth.light-rgb);
    let b = abs(truth.left-trans);
    output[i] = vec4f(max(max(a.x,a.y),a.z),max(max(b.x,b.y),b.z),mu,distance);
}

// Independent midpoint reference for oblique, finite air-only paths.
// Share the boundary illumination tables, but no step choice, response
// composition, height primitive or analytic average with the solver.
@group(0) @binding(7) var<storage,read> endpoints: array<vec4f>;
@compute @workgroup_size(64)
fn finite_air(@builtin(global_invocation_id) id: vec3u) {
    let a = endpoints[2u*id.x];
    let b = endpoints[2u*id.x+1u];
    let d = normalize(b.xyz);
    let nu = clamp(dot(d,F.sun),-1.0,1.0);
    let ds = (b.w-a.w)/4096.0;
    var tau = vec3f(0.0);
    var light = vec3f(0.0);
    for (var j=0u; j<4096u; j++) {
        let offset = a.xyz+d*(a.w+(f32(j)+0.5)*ds);
        let h = height_after(F.high,dot(normalize(offset),normalize(-F.middle)),length(offset)*0.001);
        let mu = dot(normalize(offset-F.middle),F.sun);
        let m = air_coefficients(exp(-h/8.0),exp(-h/1.2),ozone_at(h));
        let direct = SUN_POWER*sun_through(h,mu)*(m.gas*gas_phase(nu)+m.dust*dust_phase(nu));
        let ambient = (SUN_POWER*many_at(h,mu)+NIGHT)*(m.gas+m.dust);
        let delta = m.lost*(ds*0.001);
        light += exp(-tau-0.5*delta)*(direct+ambient)*(ds*0.001);
        tau += delta;
    }
    output[2u*id.x] = vec4f(exp(-tau),0.0);
    output[2u*id.x+1u] = vec4f(light,0.0);
}
