// Control for finite visibility and camera prefixes. Texture hardware
// rounded the interpolation weights even at 40 taps per cell. Cache all
// eight corners at entry, then march the same trilinear reconstruction.
fn integrate_particle(o: vec3f, d: vec3f, n: u32, a: f32, b: f32) -> vec2f {
    let count = max(1u,u32(ceil((b-a)*(12.0*f32(n)/SMOKE_SIZE))));
    let h = (b-a)/f32(count);
    let mid = o+d*(0.5*(a+b));
    let cell = vec3u(floor(mid));
    let step = d*h;
    let u = fract(mid)-step*(0.5*f32(count));
    let front = face_curve(soot_field,cell,u.xy,step.xy);
    let back = face_curve(soot_field,cell+vec3u(0,0,1),u.xy,step.xy);
    var sum = vec2f(0.0);
    for (var k=0u; k<count; k++) {
        let i = f32(k)+0.5;
        let x = front[0].x+i*(front[1].x+i*front[2].x);
        let y = back[0].x+i*(back[1].x+i*back[2].x);
        let sigma = mix(x,y,u.z+i*step.z);
        sum += sigma*vec2f(1.0,a+i*h);
    }
    return h*sum;
}
