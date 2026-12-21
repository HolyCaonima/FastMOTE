//! uses weather-space weather-globe weather-local weather-density
// WHY: build two deep opacity maps in the moving weather frame. The same optical
// depth shades the terrain and the two banks. Each column follows a sun ray. A
// second pair of columns points vertically for approximate sky occlusion.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var optical : texture_storage_3d<rgba16float, write>;
@group(0) @binding(4) var climate : texture_2d<f32>;
@group(0) @binding(5) var world : texture_cube<f32>;

fn column(xz: vec2f, land: f32, f: f32, cloud: bool, count: f32) -> vec2f {
    if (weather_rate(cloud) <= 0.0) { return vec2f(0.0); }
    let span = column_span(cloud, land);
    let y = span.x + f * span.y;
    let along = xz + sun_slope() * ((f - 0.5) * span.y);
    // At sunset consecutive levels in a sun column can be hundreds of metres
    // apart. Integrating at just their centres stamps horizontal bands into
    // the lit face. Subdivide this path only, never the near-vertical one.
    let dz = span.y / count;
    let reach = dz / max(F.weather_sun.y, 0.105);
    let taps = u32(clamp(ceil(reach / select(65.0, 170.0, cloud)), 1.0, 5.0));
    let stride = vec3f(sun_slope().x, 1.0, sun_slope().y) * dz;
    var sun = 0.0;
    for (var j = 0u; j < taps; j++) {
        let at = vec3f(along.x, y, along.y) + stride * ((f32(j) + 0.5) / f32(taps) - 0.5);
        sun += water_at(at, 1.0, cloud, true);
    }
    let sky = water_at(vec3f(xz.x, y, xz.y), 1.0, cloud, true);
    return vec2f(sun * reach / f32(taps), sky * dz);
}

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(optical);
    if (any(id.xy >= size.xy)) { return; }
    let uv = (vec2f(id.xy) + 0.5) / vec2f(size.xy);
    let xz = (uv - select(0.0, 0.5, F.planet != 0u)) * SKY_PERIOD + light_origin();
    var land = 0.0;
    if (F.planet != 0u) {
        land = globe_land(xz, 0.0);
        textureStore(optical, vec3u(id.xy, size.z - 1u), vec4f(land));
    }
    let count = f32(size.z - 1u - F.planet);
    var tau = vec4f(0.0);
    textureStore(optical, vec3u(id.xy, u32(count)), tau);
    for (var i = i32(count) - 1; i >= 0; i--) {
        let f = (f32(i) + 0.5) / count;
        let cloud = column(xz, land, f, true, count);
        let mist = column(xz, land, f, false, count);
        tau += vec4f(cloud.r, mist.r, cloud.g, mist.g);
        textureStore(optical, vec3u(id.xy, u32(i)), tau);
    }
}
