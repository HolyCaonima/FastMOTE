// WHY: incident energy for the wider lobes also arrives from neighbouring
// columns. Filter transmittance, not optical depth. The first stencil spans a
// face in each direction, the wider one reaches the corners of the next cell.
// Channels are sun through high/low layers, then skylight through high/low.
@group(0) @binding(0) var optical : texture_3d<f32>;
@group(0) @binding(1) var repeat_ : sampler;
@group(0) @binding(2) var incident_field : texture_storage_3d<rgba16float, write>;

override metadata : u32 = 0;
fn energy(p: vec3f) -> vec4f {
    let size = f32(textureDimensions(optical).z);
    let first = f32(metadata*PLUME_PLANES);
    let depth = size - f32(metadata) - first;
    let uvw = vec3f(p.xy, (first+clamp(p.z * depth, 0.5, depth - 0.5)) / size);
    return exp(-textureSampleLevel(optical, repeat_, uvw, 0.0) * WATER_DIFFUSE);
}

@compute @workgroup_size(4, 4, 4)
fn main(@builtin(global_invocation_id) id : vec3u) {
    let size = textureDimensions(incident_field);
    if (any(id >= size)) { return; }
    if (metadata != 0u && id.z == size.z - 1u) {
        let depth = f32(textureDimensions(optical).z);
        let uv = (vec2f(id.xy) + 0.5) / vec2f(size.xy);
        textureStore(incident_field, id, textureSampleLevel(optical, repeat_, vec3f(uv, 1.0 - 0.5 / depth), 0.0));
        return;
    }
    let cell = 1.0 / vec3f(vec3u(size.xy, size.z - metadata));
    let p = (vec3f(id) + 0.5) * cell;
    let r = 0.68 * cell;
    let local = energy(p);
    let x = vec3f(r.x, 0.0, 0.0);
    let y = vec3f(0.0, r.y, 0.0);
    let z = vec3f(0.0, 0.0, r.z);
    let near = (energy(p+x) + energy(p-x) + energy(p+y) + energy(p-y) + energy(p+z) + energy(p-z)) / 6.0;
    var broad = vec4f(0.0);
    for (var k = 0u; k < 8u; k++) {
        let corner = vec3f(vec3u(k, k >> 1u, k >> 2u) & vec3u(1u)) * 2.0 - 1.0;
        broad += energy(p + corner * cell * 1.28) * 0.125;
    }
    let received = 0.21 * local + 0.53 * near + 0.26 * broad;
    textureStore(incident_field, id, received);
}
