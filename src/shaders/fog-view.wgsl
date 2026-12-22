// WHY: at a ridge the four neighbouring rays may hit different mountains. Use
// only endpoints on this slope. The regular prefix is the fallback when all
// four land across the silhouette. A bilinear depth test alone left dark rims.
fn on_slope(uv: vec2f, z: f32, fallback: vec4f) -> vec4f {
    let size = textureDimensions(distant);
    let p = uv * vec2f(size.xy) - 0.5;
    let f = fract(p);
    var light = vec4f(0.0);
    var sum = 0.0;
    for (var k = 0; k < 4; k++) {
        let d = vec2i(k & 1, k >> 1);
        let pos = clamp(vec2i(floor(p)) + d, vec2i(0), vec2i(size.xy) - 1);
        let depth = textureLoad(distant, vec3i(pos, i32(FAR_KNOTS) + 1), 0).x;
        let xy = select(1.0 - f, f, d != vec2i(0));
        let weight = xy.x * xy.y * (1.0 - smoothstep(0.003, 0.025, abs(z - depth) / z));
        light += weight * textureLoad(distant, vec3i(pos, i32(FAR_KNOTS)), 0);
        sum += weight;
    }
    return mix(fallback, light / max(sum, 1e-6), smoothstep(0.015, 0.22, sum));
}

// Four cumulative depths per texel. Filter across the rays and
// interpolate depth between adjacent knots, including quartet boundaries.
fn smoke_depth(uv: vec2f, u: f32, layers: f32) -> f32 {
    if (u<=0.0) { return 0.0; }
    let x = saturate(u)*(4.0*(layers-f32(NEAR_KNOTS))-1.0);
    let k = u32(x);
    let z = f32(NEAR_KNOTS+k/4u)+0.5;
    let values = textureSampleLevel(fog,level_,vec3f(uv,z/layers),0.0);
    let j = k%4u;
    var next = values[(j+1u)%4u];
    if (j==3u && z+1.0<layers) {
        next = textureSampleLevel(fog,level_,vec3f(uv,(z+1.0)/layers),0.0).x;
    }
    return mix(values[j],next,fract(x));
}

fn near_prefix(uv: vec2f, z: f32) -> vec4f {
    let count = f32(NEAR_KNOTS);
    let layers = f32(textureDimensions(fog).z);
    let layer = fog_index(z,count);
    let i = min(NEAR_KNOTS-1u,u32(layer));
    let a = fog_edge(i);
    let b = fog_edge(i+1u);
    // Invert the actual piecewise linear reconstruction between knots,
    // not the quadratic knot distribution inside an individual slab.
    let f = saturate((z-a)/(b-a));
    let t = select(layer,f32(i)+f,F.planet!=0u);
    let clear = vec4f(0.0,0.0,0.0,1.0);
    if (F.planet!=0u && F.plume>0.0 && z<JOIN) {
        let window = smoke_window();
        if (b>window.x && a<window.x+window.y) {
            let low = smoke_depth(uv,(a-window.x)/window.y,layers);
            let high = smoke_depth(uv,(b-window.x)/window.y,layers);
            if (high>low) {
                let mid = smoke_depth(uv,(z-window.x)/window.y,layers);
                var front = clear;
                if (i!=0u) {
                    front = textureSampleLevel(fog,level_,vec3f(uv,(f32(i)-0.5)/layers),0.0);
                }
                let back = textureSampleLevel(fog,level_,vec3f(uv,(f32(i)+0.5)/layers),0.0);
                let total = -log(max(1e-12,back.a/max(1e-12,front.a)));
                let plume = high-low;
                let tau = max(0.0,total-plume)*f+clamp(mid-low,0.0,plume);
                let fraction = (1.0-exp(-tau))/max(1e-8,1.0-exp(-max(total,plume)));
                return mix(front,back,saturate(fraction));
            }
        }
    }
    let v = textureSampleLevel(fog,level_,vec3f(uv,(max(t,1.0)-0.5)/layers),0.0);
    return mix(clear,v,min(select(layer*layer,t,F.planet==1u),1.0));
}

// Compose disjoint optical paths at this pixel's own opaque hit.
fn weather_result(light: vec3f, at: vec2f, z: f32) -> vec4f {
    if (!weather_on()) { return vec4f(light, 1.0); }
    let uv = at / vec2f(F.width, F.height);
    let near_ = near_prefix(uv,z);
    var volume = near_;
    if (z > JOIN && near_.a > 0.001) {
        var far_layer = min(far_index(z), f32(FAR_KNOTS));
        if (F.planet!=0u && far_layer>EVEN_KNOTS) {
            let i = min(u32(far_layer),FAR_KNOTS-1u);
            far_layer = f32(i)+saturate((z-far_edge(i))/(far_edge(i+1u)-far_edge(i)));
        }
        let layers = f32(textureDimensions(distant).z);
        let w = (max(far_layer, 1.0) - 0.5) / layers;
        let f = textureSampleLevel(distant, level_, vec3f(uv, w), 0.0);
        var far_ = mix(vec4f(0.0, 0.0, 0.0, 1.0), f, min(far_layer, 1.0));
        if (z < WEATHER_RANGE) {
            far_ = on_slope(uv, z, far_);
        }
        volume = vec4f(near_.rgb + near_.a * far_.rgb, near_.a * far_.a);
    }
    if (F.weather_debug == 1u) { return vec4f(volume.a); }
    if (F.weather_debug == 2u) { return volume; }
    let loss = lost_in_shadow(uv, length(ray_of(at)) * z * 0.001);
    return vec4f(max(light - loss, vec3f(0.0)) * volume.a + volume.rgb, volume.a);
}
fn in_fog(light: vec3f, at: vec2f, z: f32) -> vec3f {
    return weather_result(light, at, z).rgb;
}
