// Add the packed layer only after taking the fraction. At high
// offsets, rounding a fixed z biases every sample on a horizontal ray.
fn sample_offset(field: texture_3d<f32>, q: vec3f, offset: vec3u) -> vec2f {
    let base = vec3u(floor(q))+offset;
    let f = fract(q);
    let x = vec3u(1,0,0);
    let y = vec3u(0,1,0);
    let z = vec3u(0,0,1);
    let a = mix(textureLoad(field,base,0).xy,textureLoad(field,base+x,0).xy,f.x);
    let b = mix(textureLoad(field,base+y,0).xy,textureLoad(field,base+y+x,0).xy,f.x);
    let c = mix(textureLoad(field,base+z,0).xy,textureLoad(field,base+z+x,0).xy,f.x);
    let d = mix(textureLoad(field,base+y+z,0).xy,textureLoad(field,base+y+z+x,0).xy,f.x);
    return mix(mix(a,b,f.y),mix(c,d,f.y),f.z);
}
