// On a clipped chord the tensor product of three linear basis functions
// is cubic in t in [-1/2,1/2]. Even moments are 1, 1/12, 1/80. Fetch
// each corner once, avoiding quantised hardware interpolation weights.
// xy integrate both materials. z gives the centred first moment of x.
// Restrict each z face to the chord. Keep the three coefficients of
// that quadratic paired by material. No corner tests inside the DDA.
fn face_curve(field: texture_3d<f32>, p: vec3u, u: vec2f, d: vec2f) -> mat3x2f {
    let a = textureLoad(field,p,0).xy;
    let b = textureLoad(field,p+vec3u(1,0,0),0).xy;
    let c = textureLoad(field,p+vec3u(0,1,0),0).xy;
    let e = textureLoad(field,p+vec3u(1,1,0),0).xy;
    let lo = mix(a,b,u.x);
    let hi = mix(c,e,u.x);
    let slope = mix(b-a,e-c,u.y)*d.x + (hi-lo)*d.y;
    return mat3x2f(mix(lo,hi,u.y),slope,((e-c)-(b-a))*(d.x*d.y));
}

fn q1_moments(field: texture_3d<f32>, mid: vec3f, delta: vec3f, offset: vec3u) -> vec3f {
    let p = vec3u(floor(mid))+offset;
    let u = fract(mid);
    let a = face_curve(field,p,u.xy,delta.xy);
    let b = face_curve(field,p+vec3u(0,0,1),u.xy,delta.xy);
    // Interpolation between the faces adds one power of t. The first
    // moment is needed only for the smoke channel.
    let mass = mix(a[0],b[0],u.z);
    let linear = mix(a[1].x,b[1].x,u.z)+(b[0].x-a[0].x)*delta.z;
    let quadratic = mix(a[2],b[2],u.z)+(b[1]-a[1])*delta.z;
    let cubic = (b[2].x-a[2].x)*delta.z;
    return vec3f(mass+quadratic/12.0,linear/12.0+cubic/80.0);
}
