//! uses optical-puff optical-profile weather-space weather-page-grid weather-dictionary weather-detail weather-pages weather-cube weather-virtual weather-globe weather-local weather-tree
// One workgroup owns eight nodes. One lane per octant samples the live
// medium. Compile the field on shared vertices, independently of the
// diagnostic centre probes. The next pass bounds the decoded residuals.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var world : texture_3d<f32>;
@group(0) @binding(12) var<uniform> page_table : array<vec4i,PAGE_SLOTS>;
@group(0) @binding(4) var climate : texture_2d<f32>;
@group(0) @binding(5) var smoke : texture_3d<f32>;
@group(0) @binding(6) var linear_ : sampler;
@group(0) @binding(7) var<storage, read> bounds : vec2u;
@group(0) @binding(8) var<storage, read_write> nodes : array<MediumNode>;
@group(0) @binding(9) var samples : texture_storage_3d<rg16float, write>;
@group(0) @binding(11) var<storage, read> occupied : array<u32>;

fn smoke_possible(q: vec3f, radius: f32) -> bool {
    if (F.plume <= 0.0 || tree_max(q) > 0.5*SMOKE_SIZE + radius) { return false; }
    for (var i=0u; i<F.puff_count; i++) {
        let k = puff(i);
        if (tree_max(q-(SMOKE_ORIGIN-0.5)*SMOKE_SIZE-k.xyz)<=radius+k.w) { return true; }
    }
    if (radius >= 0.9) { return true; }
    let n = textureDimensions(smoke).x;
    let coord = (q/SMOKE_SIZE + 0.5) * f32(n) - 0.5;
    // Outward rounding includes the entire trilinear footprint.
    let span = radius * f32(n) / SMOKE_SIZE;
    let lo = vec3u(clamp(floor(coord-span),vec3f(0.0),vec3f(f32(n-1u)))) / 4u;
    let hi = vec3u(clamp(ceil(coord+span),vec3f(0.0),vec3f(f32(n-1u)))) / 4u;
    let bits = (2u << hi.z) - (1u << lo.z);
    for (var y=lo.y; y<=hi.y; y++) {
        for (var x=lo.x; x<=hi.x; x++) {
            if ((occupied[x+y*(n/4u)] & bits) != 0u) { return true; }
        }
    }
    return false;
}

// A box of edge <=4096 m around a point on the planet changes either
// projected cube coordinate by less than one texel. Include the bilinear
// support on both sides. Near a face seam retain the full planetary range.
fn datum_range(point: vec3f) -> vec2f {
    let uv = cube_coordinates(point);
    let face = i32(uv.z);
    let n = 384;
    let c = vec2i(floor(uv.xy * f32(n)));
    if (any(c < vec2i(1)) || any(c >= vec2i(n-1))) { return vec2f(0.0,EARTH_CEILING); }
    var lo = EARTH_CEILING;
    var hi = 0.0;
    for (var i=0; i<9; i++) {
        let xy = vec2u(c+vec2i(i%3,i/3)-1);
        let tile = xy.x/64u + 6u*(xy.y/64u) + 36u*u32(face);
        let h = textureLoad(world,tail_origin(tile)+vec3u(xy%64u+1u,0u),0).a;
        lo = min(lo,h);
        hi = max(hi,h);
    }
    return vec2f(lo-1.0,hi+1.0);
}

// Test intervals, including the entire support of the filtered height maps.
// A cell which fails all three tests can be omitted even between probes.
fn support_at(centre: vec3f, reach: f32, ground: vec2f, datum: vec2f) -> u32 {
    let p = weather_point(centre);
    let slope = 1.0 - smoothstep(0.0,450.0,F.cloud_base);
    let base = mix(datum,ground,slope) + F.cloud_base;
    let fog = ground + F.fog_top;
    let r = reach * 1.02 + 0.02;
    let cloud = F.cloud_density > 0.0 && p.y + r >= base.x && p.y - r <= base.y + F.cloud_depth;
    let mist = F.fog_density > 0.0 && p.y + r >= fog.x - F.fog_depth && p.y - r <= fog.y;
    let q = weather_vector(centre) - F.smoke_site + (SMOKE_ORIGIN-0.5)*SMOKE_SIZE;
    // A compiled smoke vertex may extend its trilinear support by one cell.
    let plume = smoke_possible(q,r+SMOKE_SIZE/(2.0*f32(textureDimensions(smoke).x)));
    return u32(cloud) | (u32(mist)<<1u) | (u32(plume)<<2u);
}

var<workgroup> taps : array<vec4f,64>;
var<workgroup> masks : array<u32,64>;
var<workgroup> land : array<vec2f,8>;

@compute @workgroup_size(64)
fn main(@builtin(workgroup_id) group: vec3u, @builtin(local_invocation_index) lane: u32) {
    let level = group.z / 8u;
    let s = tree_size(level);
    let which = lane / 8u;
    let k = lane & 7u;
    let ijk = 2u * vec3u(group.xy,group.z%8u) + tree_octant(which);
    let origin = tree_origin(level,s);
    let centre = origin + (vec3f(ijk) + 0.5)*s;
    if (k == 0u) { land[which] = datum_range(centre-F.middle); }
    workgroupBarrier();
    let datum = land[which];
    let radius = tree_max(weather_vector(centre).xzz);
    let ground = select(vec2f(-f32(bounds.x), f32(bounds.y)), datum, radius > 12100.0+s);
    let rel = centre + (vec3f(tree_octant(k))-0.5)*(0.5*s);
    let mask = support_at(rel,0.434*s,ground,datum);
    let p = weather_point(rel);
    var water = vec2f(0.0);
    if ((mask & 3u) != 0u) { water = planet_media(p,0.05*s); }
    var soot = 0.0;
    if ((mask & SMOKE_BIT) != 0u) {
        let uv = SMOKE_ORIGIN + (weather_vector(rel)-F.smoke_site)/SMOKE_SIZE;
        if (all(uv >= vec3f(0.0)) && all(uv <= vec3f(1.0))) {
            soot = (textureSampleLevel(smoke,linear_,uv,0.0).a + puff_at((uv-SMOKE_ORIGIN)*SMOKE_SIZE))*F.plume;
        }
    }
    let density = vec4f(water,soot,water.x + water.y + soot);
    taps[lane] = density;
    masks[lane] = mask;
    if (level >= TREE_FINE) {
        let vertex = 2u*ijk + tree_octant(k);
        var coefficient = vec2f(0.0);
        if ((mask & 3u) != 0u) {
            let pos = origin + vec3f(vertex) * (0.5*s);
            coefficient = planet_media(weather_point(pos),0.05*s);
        }
        textureStore(samples,vertex+field_offset(level),vec4f(coefficient,0.0,0.0));
    }
    workgroupBarrier();
    if (k != 0u) { return; }
    var sum = vec4f(0.0);
    var lo = 1e20;
    var hi = 0.0;
    var flags = 0u;
    for (var j=0u; j<8u; j++) {
        let v = taps[lane+j];
        lo = min(lo,v.w);
        hi = max(hi,v.w);
        sum += v;
        let bits = masks[lane+j];
        flags |= bits | (bits << (3u+3u*j));
    }
    let mean = sum * 0.125;
    let id = tree_id(ijk,level);
    var child = NO_CHILD;
    let next = vec3i(floor((centre-tree_origin(level+1u,0.5*s))/s));
    // This flag is diagnostic only. A probe range cannot justify
    // dropping child links. Optical coarsening is decided per chord.
    let uniform_ = lo > 0.0 && (flags & SMOKE_BIT) == 0u && s <= 4.0 && 1.733*s*(hi-lo) < 0.0004;
    if (flags != 0u && level+1u < TREE_LEVELS && all(next >= vec3i(0)) && all(next < vec3i(8))) {
        child = tree_id(2u*vec3u(next),level+1u);
    }
    if (uniform_) { flags |= EVEN_WATER; }
    let normal = normalize(centre-F.middle);
    let air = air_column(normal);
    let page = column_page(normal);
    child = (child & 65535u) | (page << 16u);
    var v = weather_vector(cross(F.spin,normalize(centre-F.middle)));
    if (mean.z > 0.0) {
        let uv = SMOKE_ORIGIN + (weather_vector(centre)-F.smoke_site)/SMOKE_SIZE;
        v = mix(v,textureSampleLevel(smoke,linear_,uv,0.0).xyz,mean.z/mean.w);
    }
    let g = mix(mix(0.74f,-0.32f,0.19f),F.smoke_g,smoke_share(mean.x+mean.y,mean.z));
    nodes[id] = MediumNode(child,flags,pack2x16float(mean.xy),pack2x16float(vec2f(lo,hi)),
        pack2x16float(vec2f(mean.z,g)),pack2x16float(air.rg),pack2x16float(v.xz),pack2x16float(vec2f(v.y,air.b)));
}
