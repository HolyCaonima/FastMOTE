//! uses weather-page-grid weather-dictionary weather-detail weather-pages weather-cube
// Each group owns a physical slot. A new climate generation invalidates
// all pairs together. Within a generation only incoming slabs need work.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var state : texture_cube<f32>;
@group(0) @binding(4) var atlas : texture_storage_3d<rgba16float,write>;
@group(0) @binding(5) var<storage,read_write> tags : array<vec4i,PAGE_SLOTS>;
@group(0) @binding(6) var solver : texture_2d_array<f32>;

fn border_texel(pixel: vec2i, face: u32) -> vec4f {
    if (all(pixel>=vec2i(0)) && all(pixel<vec2i(384))) {
        return textureLoad(solver,pixel,i32(face),0);
    }
    // Map the skirt to a *centre* on the adjoining face. Projecting
    // through a linear cube sampler here would filter the edge twice.
    let n = sphere((vec2f(pixel)+0.5)/192.0-1.0,face);
    let adj = cube_coordinates(n);
    let xy = clamp(vec2i(adj.xy*384.0),vec2i(0),vec2i(383));
    return textureLoad(solver,xy,i32(adj.z),0);
}

@compute @workgroup_size(8,8)
fn tail(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy>=vec2u(66u))) { return; }
    let tile = id.z;
    let face = tile/36u;
    let pixel = vec2i(id.xy)-1+64*vec2i(i32(tile%6u),i32((tile/6u)%6u));
    let inner = clamp(pixel,vec2i(0),vec2i(383));
    var value = border_texel(pixel,face);
    if (all(inner!=pixel)) {
        value = (border_texel(inner,face) + border_texel(vec2i(inner.x,pixel.y),face)
            + border_texel(vec2i(pixel.x,inner.y),face))/3.0;
    }
    textureStore(atlas,tail_origin(tile)+vec3u(id.xy,0u),value);

    // Each 4 by 4 angular cell owns an 8 by 8 stencil. The extra
    // 1.5 texels per side include bilinear filtering and page drift.
    if (any(id.xy>=vec2u(16))) { return; }
    let key = 16u*vec2u(tile%6u,(tile/6u)%6u)+id.xy;
    let base = vec2i(4u*key)-2;
    var lo = EARTH_CEILING;
    var slope = vec2f(0.0);
    var hi = 0.0;
    if (any(base<vec2i(0)) || any(base>vec2i(376))) {
        // A patch touching another cube face inherits planetary bounds.
        lo = 0.0;
        hi = EARTH_CEILING;
        slope = vec2f(EARTH_CEILING);
    } else {
        for (var y=0; y<8; y++) {
            for (var x=0; x<8; x++) {
                let sample_ = textureLoad(solver,base+vec2i(x,y),i32(face),0).a;
                let at = base+vec2i(x,y);
                let left = textureLoad(solver,at-vec2i(min(x,1),0),i32(face),0).a;
                let below = textureLoad(solver,at-vec2i(0,min(y,1)),i32(face),0).a;
                slope = max(slope,abs(vec2f(left,below)-sample_));
                lo = min(lo,sample_);
                hi = max(hi,sample_);
            }
        }
    }
    textureStore(atlas,optical_tile(vec3u(key,face)),vec4f(lo,hi,ceil(slope*1.001)));
}

var<workgroup> dirty : u32;
@compute @workgroup_size(64)
fn bricks(@builtin(workgroup_id) group: vec3u, @builtin(local_invocation_index) lane: u32) {
    let rank = group.x>>9u;
    let s = page_width(rank);
    let offset = vec3i(vec3u(group.x,group.x>>3u,group.x>>6u)&vec3u(7u));
    let key = vec3i(floor(page_focus()/s))-4+offset;
    let slot = page_slot(key,rank);
    let physical = physical_page(key,rank);
    if (lane==0u) {
        // The lookup lies on the reference sphere. Cull only disjoint
        // boxes. The extra metre protects both sides of a rounded key.
        let radial = abs(length((vec3f(key)+0.5)*s)-PAGE_RADIUS);
        let live = radial <= 0.867*s+1.0;
        let old = tags[slot];
        dirty = u32(live && (F.climate_step!=0.0 || (old.w&65535)!=i32(physical+1u) || any(old.xyz!=key)));
        tags[slot] = vec4i(key,select(0,i32(physical+1u + (dirty<<16u)),live));
    }
    if (workgroupUniformLoad(&dirty)==0u) { return; }
    for (var i=lane; i<729u; i+=64u) {
        let xyz = vec3u(i%9u,(i/9u)%9u,i/81u);
        let p = vec3f(8*key+vec3i(xyz))*(s/8.0);
        let n = normalize(p);
        let air = textureSampleLevel(state,repeat_,n,0.0);
        let band = weather_band(n*PAGE_RADIUS-cross(F.page_drift,n),0.0);
        let at = page_origin(physical)+xyz;
        textureStore(atlas,at,air);
        textureStore(atlas,at+vec3u(0u,0u,9u),band);
    }
}
