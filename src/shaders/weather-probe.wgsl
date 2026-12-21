//! uses weather-space weather-globe weather-local
// Read-only validation of the live climate, coordinate transforms, relief and smoke.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var world : texture_cube<f32>;
@group(0) @binding(4) var climate : texture_2d<f32>;
@group(0) @binding(5) var smoke : texture_3d<f32>;
@group(0) @binding(6) var<storage, read> points : array<vec4f>;
@group(0) @binding(7) var<storage, read_write> results : array<vec4f>;
@group(0) @binding(8) var fog : texture_3d<f32>;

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
