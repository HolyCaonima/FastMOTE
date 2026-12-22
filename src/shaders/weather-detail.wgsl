// Periods alias the same eight resident pages. Since siblings are
// adjacent at every level, hardware filters across page and mip faces
// in a single lookup. Zero is the common corner of the eight pages.
fn globe_noise(p: vec3f, lod: f32) -> vec4f {
    return textureSampleLevel(grain,repeat_,p+0.5,lod);
}
