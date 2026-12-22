// The six directional slabs share a single texture, with a clamped
// trilinear footprint in each. Use their zeroth angular moment for an
// isotropic bounce. The unscattered solar beam stays separate.
fn incident_mean(field: texture_3d<f32>, linear_: sampler, p: vec3f) -> vec3f {
    let n = f32(textureDimensions(field).x);
    let at = clamp(p,vec3f(0.5/n),vec3f(1.0-0.5/n));
    var sum = vec3f(0.0);
    for (var i=0u; i<6u; i++) {
        let uvw = vec3f(at.xy,(at.z+f32(i))/6.0);
        sum += textureSampleLevel(field,linear_,uvw,0.0).rgb;
    }
    return sum/6.0;
}

// Fade the angular boundary approximation through the outer two cells.
// The field itself, including its extinction, is unchanged at the join.
fn incident_weight(field: texture_3d<f32>, p: vec3f) -> f32 {
    let q = abs(p-0.5);
    let margin = 0.5-max(q.x,max(q.y,q.z));
    return smoothstep(0.0,2.0,margin*f32(textureDimensions(field).x));
}
