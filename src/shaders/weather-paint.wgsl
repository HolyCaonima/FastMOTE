//! uses weather-dictionary
// Materialise the shared periodic leaf pages once. Texel centres, edges
// and the smallest mips must all agree with the unpaged source.
@group(0) @binding(0) var source : texture_3d<f32>;
@group(0) @binding(1) var leaves : texture_storage_3d<rgba8unorm,write>;

@compute @workgroup_size(4,4,4)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(leaves);
    if (any(id>=size)) { return; }
    let level = firstLeadingBit(NOISE_EXTENT.x)-firstLeadingBit(size.x);
    // Place negative keys before positive ones, with the zero corner
    // at the centre of the pool. A half turn swaps the two pages of
    // each axis at every mip, including the 2 x 2 x 2 tail.
    let pixel = id ^ (size >> vec3u(1u));
    textureStore(leaves,id,textureLoad(source,pixel,i32(level)));
}
