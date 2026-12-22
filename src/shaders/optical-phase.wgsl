// The angular kernel is shared by the screen and arbitrary connections.
const CARBON_ALBEDO = vec3f(0.48,0.455,0.435);
fn hg(mu: f32, g: f32) -> f32 {
    let m = 1.0 + g * g - 2.0 * g * mu;
    return (1.0 - g * g) * inverseSqrt(m * m * m) / (4.0 * PI);
}
fn water_phase(nu: f32) -> f32 {
    return mix(hg(nu,0.74),hg(nu,-0.32),0.19);
}
