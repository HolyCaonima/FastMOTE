
// One set of counts per invocation. A filtered sample is one request.
var<private> work: vec4u;
@group(0) @binding(18) var<storage,read_write> usage_: array<vec4u>;
fn read_voxel(image: texture_3d<f32>, p: vec3u, lod: i32) -> vec4f {
    work.x++;
    return textureLoad(image,p,lod);
}
fn sample_volume(image: texture_3d<f32>, s: sampler, p: vec3f, lod: f32) -> vec4f {
    work.y++;
    return textureSampleLevel(image,s,p,lod);
}
fn sample_plane(image: texture_2d<f32>, s: sampler, p: vec2f, lod: f32) -> vec4f {
    work.y++;
    return textureSampleLevel(image,s,p,lod);
}
