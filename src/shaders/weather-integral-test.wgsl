//! uses optical-probe light fog-grid weather-air weather-shadow fog-view weather-space optical-profile weather-page-grid weather-tree optical-polynomial optical-water optical-section optical-puff optical-particle optical-soot
// Offscreen validation only. Uniform quadrature in the live fine fields
// ignores all parent predictions, masks, cell tests and optical centroids.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var medium_atlas : texture_3d<f32>;
@group(0) @binding(3) var<storage,read> envelopes : array<OpticalBounds>;
@group(0) @binding(4) var soot_field : texture_3d<f32>;
@group(0) @binding(6) var<storage,read> soot_blocks : array<u32>;
@group(0) @binding(7) var<storage,read_write> results : array<vec4f>;
@group(0) @binding(8) var sunlight : texture_2d<f32>;
@group(0) @binding(9) var<storage,read> weather_nodes : array<MediumNode>;

fn triple(i: u32) -> vec3f {
    return vec3f(unit(hash(3u*i)),unit(hash(3u*i+1u)),unit(hash(3u*i+2u)));
}
@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) tid: vec3u, @builtin(num_workgroups) num: vec3u) {
    let i = tid.x;
    // All adjacent pairs down to the 4096 m parent. Keep the same
    // quadrature tolerance by resolving long chords more densely.
    let level = select(7u+i%8u,1u+i%6u,i>=4096u);
    let size = tree_size(level);
    let c = 3.0+9.0*triple(i+53u);
    var step = 3.2*(triple(i+4096u)-0.5);
    if (i%5u==0u) { step = vec3f(0.75,-0.75,0.0); }
    if (i%5u==1u) { step = vec3f(0.0,0.0,-2.0); }
    let p = tree_origin(level,size)+size*c;
    let chord = water_chord(p,size*step,level,0.00018,3u);
    let direct = water_chord(p,size*step,level,0.0004,0u);
    var reference = 0.0;
    let count = select(256u,2048u,level<7u);
    // Pairwise blocks prevent a long float sum swamping the residual.
    for (var block=0u; block<count; block+=32u) {
        var subtotal = 0.0;
        for (var k=0u; k<32u; k++) {
            let u = (f32(block+k)+0.5)/f32(count)-0.5;
            let value = sample_offset(medium_atlas,2.0*(c+step*u),field_offset(level));
            subtotal += value.x+value.y;
        }
        reference += subtotal;
    }
    let metres = size*length(step);
    let truth = metres*reference/f32(count);
    results[4u*i] = vec4f(metres*(chord.x+chord.y),chord.zw,truth);
    results[4u*i+1u] = vec4f(metres*(direct.x+direct.y),direct.zw,truth);

    // Include exact horizontal axes, tilted and reversed rays through
    // the plume. None of the reference samples reads its occupancy bits.
    let r = triple(i+9000u);
    var dir = normalize(triple(i+18000u)-0.5);
    if (i%4u==0u) { dir = vec3f(1.0,0.0,0.0); }
    if (i%4u==1u) { dir = vec3f(0.0,0.0,-1.0); }
    // A 12 m section at several window sizes. Compare both material
    // channels after applying the long display path to the short chord.
    let width_m = 12.0/mix(260.0,1600.0,r.x);
    let mid = (triple(i+20000u)-0.5)*12.0;
    let delta = dir*width_m;
    let l = water_level(mid,delta);
    let s = tree_size(l);
    let origin = tree_origin(l,s);
    let tint = section_water(mid,delta);
    var exact = vec2f(0.0);
    for (var k=0u; k<32u; k++) {
        let u = (f32(k)+0.5)/32.0-0.5;
        let q = (mid-origin+u*delta)*(2.0/s);
        exact += sample_offset(medium_atlas,q,field_offset(l));
    }
    results[6u*num.x*64u+i] = vec4f(tint.xy,exact/32.0);
    let centre = F.smoke_site+vec3f(r.x-0.5,r.y*1.2,r.z-0.5);
    let start = centre-0.85*dir;
    let path = soot_chord(start,dir,1.7);
    let n = f32(textureDimensions(soot_field).x);
    var tau = 0.0;
    for (var k=0u; k<1024u; k++) {
        let q = SMOKE_ORIGIN+(start-F.smoke_site+dir*(1.7*(f32(k)+0.5)/1024.0))/SMOKE_SIZE;
        tau += sample_offset(soot_field,q*(n-1.0),vec3u(0u)).x;
    }
    results[4u*i+2u] = vec4f(path,tau*(F.plume*1.7/1024.0),length(dir));
    let at = vec2u(i%256u,((i/256u)%16u)*4u);
    results[4u*i+3u] = textureLoad(sunlight,at,0);
    // Sweep thin, grazing and full-depth intervals across both profiles.
    let h = 2.0*r.x-0.5;
    let width = select(exp2(20.0*r.y-18.0),0.0,i%11u==0u);
    let edge = 0.85*r.z-0.15;
    var bank = vec3f(0.0);
    for (var k=0u; k<1024u; k++) {
        let x = h+width*((f32(k)+0.5)/1024.0-0.5);
        let cloud = smoothstep(0.0,0.10,x)*smoothstep(0.0,0.20,1.0-x);
        bank.x += cloud;
        bank.z += cloud*smoothstep(-0.045,0.23,edge-0.18*(1.0-cloud));
        bank.y += smoothstep(0.0,0.20,x)*smoothstep(0.0,0.58,0.92-x);
    }
    let mean = bank_mean(h,width,CLOUD_SHAPE);
    let domain = vec4f(0.0,F.cloud_depth+EARTH_CEILING,r.z*EARTH_CEILING/(F.cloud_depth+EARTH_CEILING),0.65*r.y);
    let y = light_height(r.x,domain);
    let inverse = light_index(y,domain);
    let offset = 4u*num.x*64u;
    results[offset+i] = vec4f(h,bank/1024.0);
    results[offset+num.x*64u+i] = vec4f(abs(r.x-inverse),gated_cloud(h,width,mean,edge),mean,
                                      bank_mean(h,width,MIST_SHAPE));
}

// Test the sampled camera and light prefixes in a smoke-only frame.
// Vary the opaque stop independently of column centres. Never consult
// a support mask, a DDA face or a cached optical depth in the oracle.
@group(0) @binding(10) var fog : texture_3d<f32>;
@group(0) @binding(11) var opacity : texture_3d<f32>;
@group(0) @binding(12) var level_ : sampler;
@group(0) @binding(13) var repeat_ : sampler;
@group(0) @binding(14) var distant : texture_3d<f32>;
@group(0) @binding(15) var shafts : texture_3d<f32>;

fn soot_reference(start: vec3f, delta: vec3f) -> f32 {
    let n = f32(textureDimensions(soot_field).x-1u);
    var tau = 0.0;
    for (var k=0u;k<1536u;k++) {
        let p = start+delta*((f32(k)+0.5)/1536.0);
        let q = SMOKE_ORIGIN+(p-F.smoke_site)/SMOKE_SIZE;
        if (all(q>=vec3f(0.0)) && all(q<vec3f(1.0))) {
            tau += sample_offset(soot_field,q*n,vec3u(0)).x+puff_at(p-F.smoke_site);
        }
    }
    return exp(-tau*(F.plume*length(delta)/1536.0));
}

@compute @workgroup_size(64)
fn receivers(@builtin(global_invocation_id) id: vec3u) {
    let r = triple(id.x+65536u);
    let target_ = F.smoke_site+vec3f(r.x-0.5,1.6*r.y,r.z-0.5);
    let point = F.weather_east*target_.x-normalize(F.middle)*target_.y+F.weather_north*target_.z;
    let size = textureDimensions(fog);
    let screen = vec2f(F.width,F.height);
    let z = dot(point,F.ahead);
    let xy = axis_of(F)+vec2f(dot(point,F.right),-dot(point,F.up))*F.focal/z;
    let uv = (floor(clamp(xy/screen,vec2f(0.0),vec2f(0.9999))*vec2f(size.xy))+0.5)/vec2f(size.xy);
    let beam = weather_vector(ray_of(uv*screen));
    let exact = soot_reference(vec3f(0.0),beam*z);
    let old = textureSampleLevel(fog,level_,vec3f(uv,(2.0*z-0.5)/f32(size.z)),0.0).a;
    let start = point-select(0.0,7.0,id.x%2u==0u)*F.sun;
    let shadow = weather_shadow(start);
    let sun = soot_reference(weather_vector(start),F.weather_sun*16.0);
    results[2u*id.x] = vec4f(near_prefix(uv,z).a,exact,old,z);
    results[2u*id.x+1u] = vec4f(shadow,sun,plume_tau(start),0.0);
}

@group(0) @binding(16) var<storage,read> rays: array<vec4f>;
@compute @workgroup_size(32)
fn free_paths(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    let a = rays[2u*i];
    let b = rays[2u*i+1u];
    let start = weather_vector(a.xyz);
    let dir = weather_vector(normalize(b.xyz));
    let n = f32(textureDimensions(soot_field).x-1u);
    let step = (b.w-a.w)/4096.0;
    var depth = 0.0;
    var at = b.w;
    for (var k=0u; k<4096u; k++) {
        let t = a.w+step*(f32(k)+0.5);
        let uv = SMOKE_ORIGIN+(start+dir*t-F.smoke_site)/SMOKE_SIZE;
        if (all(uv>=vec3f(0.0)) && all(uv<vec3f(1.0))) {
            let mass=sample_offset(soot_field,uv*n,vec3u(0)).x*step*F.plume;
            // Invert the constant-density reference step, avoiding a
            // half-step offset when checking a sub-millimetre crossing.
            if (depth<0.12 && depth+mass>=0.12) { at=t+step*((0.12-depth)/mass-0.5); }
            depth+=mass;
        }
    }
    results[i]=vec4f(exp(-depth),at,depth,0.0);
}

@compute @workgroup_size(64)
fn kernels(@builtin(global_invocation_id) id: vec3u) {
    let r = triple(id.x+2100u);
    let centre = puff(id.x%F.puff_count);
    let d = normalize(triple(id.x+533u)-0.5);
    let o = centre.xyz+(r-0.5)*centre.w-d*0.7;
    let span = vec2f(0.1,0.3+r.x);
    let chord = puff_chord(o,d,span);
    var oracle = vec2f(0.0);
    for(var k=0u;k<4096u;k++) {
        let t = mix(span.x,span.y,(f32(k)+0.5)/4096.0);
        oracle += puff_at(o+d*t)*vec2f(1.0,t);
    }
    results[id.x] = vec4f(chord,oracle*((span.y-span.x)/4096.0));
}
