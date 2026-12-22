// The camera and visibility march control changes this one leaf.
fn integrate_particle(o: vec3f, d: vec3f, n: u32, t: f32, end: f32) -> vec2f {
    let h = end-t;
    let mid = 0.5*(t+end);
    let integral = q1_moments(soot_field,o+d*mid,d*h,vec3u(0));
    let mass = max(0.0,h*integral.x);
    return vec2f(mass,clamp(mass*mid+h*h*integral.z,mass*t,mass*end));
}
