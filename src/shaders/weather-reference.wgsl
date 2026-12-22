//! uses optical-profile light weather-space weather-page-grid weather-pages weather-direct weather-globe weather-local weather-density weather-hit
// WHY: an independent transmittance reference for the quality test. Follow the
// centre pixel in each 5 x 5 block, taking short, equal steps all the way to
// the real surface. No froxels, depth reduction, skip bounds or reprojection.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var surface : texture_depth_2d;
@group(0) @binding(4) var<storage, read_write> values : array<f32>;
@group(0) @binding(5) var climate : texture_2d<f32>;
@group(0) @binding(6) var world : texture_cube<f32>;
@group(0) @binding(7) var<storage, read> splat_hits : array<vec2u>;
override stride : f32 = 4.0;

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(surface) / 5u;
    if (any(id.xy >= size)) { return; }
    let pixel = id.xy * 5u + 2u;
    let ray = ray_of(vec2f(pixel) + 0.5);
    let unit_ray = normalize(ray);
    let depth = weather_depth(surface, pixel);
    let end = min(WEATHER_RANGE, length(ray) * F.near / max(depth, 1e-9));
    var tau = 0.0;
    for (var s = 0.0; s < end && tau < 12.0; s += stride) {
        let ds = min(end - s, stride);
        let d = s + 0.5 * ds;
        let p = weather_point(unit_ray * d);
        tau += ds * water(p, 0.0) * select(1.0 - smoothstep(0.74 * WEATHER_RANGE, WEATHER_RANGE, d), 1.0, F.planet != 0u);
    }
    values[id.y * size.x + id.x] = exp(-tau);
}

// Orbital truth from the unpaged textures. Clip against the actual
// opaque surface and the two spherical supports. Resolve height from
// the radial vector at every sample, without a linearised profile.
@compute @workgroup_size(8,4)
fn shell(@builtin(global_invocation_id) id: vec3u) {
    let pixel = id.xy*10u+5u;
    let index = id.x+id.y*(textureDimensions(surface).x/10u);
    values[index] = -1.0;
    let ray = ray_of(vec2f(pixel)+0.5);
    let view = normalize(ray);
    let line = camera_line(vec2f(pixel)+0.5,ray);
    let axis = line.w;
    let normal = -line.xyz;
    let lateral = dot(normal,normal);
    let r = 6371000.0+F.cloud_base;
    let high = r+F.cloud_depth+EARTH_CEILING;
    if (axis<=0.0 || lateral>=r*r) { return; }
    // A depth floor of 1e-9 at a 2 cm near plane truncates the
    // reference to 20,000 km. Clip only to a real opaque endpoint.
    let start = -sqrt(high*high-lateral);
    // Use the raw inverse metres of the same winning splat. Multiplying
    // by the near plane and dividing back can move a lunar endpoint 64 m.
    let winner = splat_hits[pixel.y*u32(F.width)+pixel.x];
    let depth = max(textureLoad(surface,pixel,0)/F.near,bitcast<f32>(winner.y));
    var end = -sqrt(r*r-lateral);
    if (depth>0.0) { end = min(end,fma(-axis,depth,length(ray))/depth); }
    if (axis+start<WEATHER_RANGE || end<=start) { return; }
    // Keep the oracle below 7 m per vertical sample across the taller DEM.
    let ds = (end-start)/1152.0;
    var tau = 0.0;
    for (var j=0u; j<1152u; j++) {
        let s = start+ds*(f32(j)+0.5);
        let t = axis+s;
        let point = s*view-normal;
        let n = normalize(point);
        let air = air_column(n);
        let h = length(point)-6371000.0;
        let fp = max(t/F.focal,170.0*smoothstep(36000.0,270000.0,t));
        let density = globe_density(n,point-cross(F.world_drift,n),h,air,air.a,fp,
                                    vec2f(F.cloud_density,0.0),fp>=170.0);
        tau += ds*density.x;
    }
    values[index] = exp(-tau);
}

// The host specifies the entire interval in a local frame in double
// precision. No runtime clipping, page bounds or fitted coefficients.
@group(0) @binding(8) var<storage, read> chords : array<vec4f>;
@compute @workgroup_size(32)
fn path_reference(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x*4u;
    let d = chords[i+1u].xyz;
    let q = chords[i+2u];
    let settings = chords[i+3u];
    let count = select(1024u,4096u,q.w>10000.0);
    let ds = q.w/f32(count);
    var tau = 0.0;
    for (var j=0u; j<count; j++) {
        let p = q.xyz+d*((f32(j)+0.5)*ds);
        let up = normalize(p);
        let air = air_column(up);
        let density = globe_density(up,p-cross(F.world_drift,up),length(p)-6371000.0,
                                    air,air.a,settings.z,settings.xy,true);
        tau += ds*(density.x+density.y);
    }
    values[id.x] = exp(-tau);
}
