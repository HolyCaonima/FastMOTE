// WHY: sky, solid hits and volume samples share the planet's aerial perspective.
fn droplet(source: vec3f, uv: vec2f, address: vec4f, km: f32) -> vec3f {
    let light = haze_at(source,address,km);
    return max(vec3f(0.0), light - lost_in_shadow(uv, km));
}
