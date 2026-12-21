//! uses weather-hit
// WHY: a conservative maximum over every full-resolution pixel touched by a
// distant column's bilinear footprint. A single sky pixel keeps the ray open.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var terrain_z : texture_depth_2d;
@group(0) @binding(2) var stops : texture_storage_2d<rg32float, write>;
@group(0) @binding(3) var<storage, read> splat_hits : array<vec2u>;

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(stops);
    if (any(id.xy >= size)) { return; }
    let screen = textureDimensions(terrain_z);
    let lo = (id.xy * screen) / size;
    let hi = min(screen, ((id.xy + 1u) * screen + size - 1u) / size);
    var least = 1.0;
    for (var y = lo.y; y < hi.y; y++) {
        for (var x = lo.x; x < hi.x; x++) {
            least = min(least, weather_depth(terrain_z, vec2u(x, y)));
        }
        if (least == 0.0) { break; }
    }
    let pixel = min((2u * id.xy + 1u) * screen / (size * 2u), screen - 1u);
    let centre = weather_depth(terrain_z, pixel);
    textureStore(stops, id.xy, vec4f(F.near / max(vec2f(least, centre), vec2f(1e-9)), 0.0, 0.0));
}
