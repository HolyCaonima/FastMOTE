//! uses weather-page-grid weather-dictionary weather-detail weather-pages weather-cube weather-virtual
// Native verification only. The host swaps in missing and stale directory
// entries. Sample the actual lookup and independent source textures.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var world : texture_3d<f32>;
@group(0) @binding(4) var<uniform> page_table : array<vec4i,PAGE_SLOTS>;
@group(0) @binding(5) var source : texture_3d<f32>;
@group(0) @binding(6) var solver : texture_cube<f32>;
@group(0) @binding(7) var<storage,read_write> results : array<vec4f>;

fn worst4(v: vec4f) -> f32 { return max(max(v.x,v.y),max(v.z,v.w)); }
@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) index: vec3u) {
    let i = index.x;
    let u = vec3f(unit(hash(i*3u)),unit(hash(i*3u+1u)),unit(hash(i*3u+2u)))-0.5;
    // Include exact brick faces, wrapped negative coordinates and fractional LODs.
    var q = 3.0*u;
    if ((i&1u)==0u) { q[(i/2u)%3u] = 0.25*round(q[(i/2u)%3u]*4.0); }
    let lod = f32(i%25u)/4.0;
    let diff = abs(globe_noise(q,lod)-textureSampleLevel(source,repeat_,q,lod));
    let far = normalize(u);
    let tail = abs(tail_air(far)-textureSampleLevel(solver,repeat_,far,0.0));
    let n = normalize(page_focus()+u*7600.0);
    let p = n*PAGE_RADIUS;
    let slot = column_page(n);
    let rank = select(slot>>8u,4u,slot==PAGE_NONE);
    var expected = tail_air(n);
    if (rank<4u) { expected = page_read(p/page_width(rank),slot,false); }
    let climate = abs(air_column(n)-expected);
    results[2u*i] = vec4f(worst4(diff),worst4(tail/vec4f(1.0,1.0,1.0,2300.0)),f32(rank),worst4(climate));
    // Independent reconstruction of the shared positive face of a brick.
    let level = i%4u;
    let grid = p/page_width(level);
    var neighbour = floor(grid);
    neighbour[(i/4u)%3u]+=1.0;
    let a = resident_page(grid,level);
    let b = resident_page(neighbour,level);
    var mismatch = 0.0;
    if (a!=PAGE_NONE && b!=PAGE_NONE) {
        let stride = vec3u(neighbour-floor(grid))*8u;
        let pixel = vec3u(8.0*fract(grid))*(vec3u(1u)-stride/8u);
        for (var j=0u; j<=9u; j+=9u) {
            let v = pixel+vec3u(0u,0u,j);
            mismatch += worst4(abs(textureLoad(world,page_origin(a)+v+stride,0) -
                textureLoad(world,page_origin(b)+v,0)));
        }
    }
    let band = virtual_column(n,256.0,true);
    let plain = weather_band(p-cross(F.world_drift,n),256.0);
    results[2u*i+1u] = vec4f(mismatch,f32(a!=PAGE_NONE && b!=PAGE_NONE),worst4(abs(band-plain)),
        worst4(abs(air_column(n)-textureSampleLevel(solver,repeat_,n,0.0))/vec4f(1.0,1.0,1.0,2300.0)));
}

// Check every packed height envelope against the unpaged cube at the
// centre and both ends of a 20 km lateral path. Aim at tile corners.
@compute @workgroup_size(64)
fn supports(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    let tile = vec3u(i%96u,(i/96u)%96u,i/9216u);
    let signs = vec2f(f32(hash(i)&1u),f32(hash(i+1u)&1u));
    let uv = (vec2f(tile.xy)+mix(vec2f(0.5),signs,0.999))/96.0;
    let up = normalize(sphere(2.0*uv-1.0,tile.z));
    let axis = normalize(cross(up,select(vec3f(1,0,0),vec3f(0,1,0),abs(up.x)>0.8)));
    let a = 6.2831853*unit(hash(i+13u));
    let dir = cos(a)*axis+sin(a)*cross(up,axis);
    let l = textureLoad(world,optical_tile(tile),0);
    let h = tail_air(up).a;
    let step = dir*(10000.0/PAGE_RADIUS);
    let h0 = textureSampleLevel(solver,repeat_,up-step,0.0).a;
    let h1 = textureSampleLevel(solver,repeat_,up+step,0.0).a;
    let lo = min(h,min(h0,h1));
    let hi = max(h,max(h0,h1));
    let excess = max(h-lo,hi-h)-0.77*(l.z+l.w);
    results[i] = vec4f(max(l.x-lo,hi-l.y),excess,l.y-l.x,hi-lo);
}
