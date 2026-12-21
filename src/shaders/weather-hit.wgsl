// The hull closes holes, but often lies behind the winning splat. A
// ridge can expose that difference as bands in the endpoint integral.
fn weather_depth(surface_: texture_depth_2d, pixel: vec2u) -> f32 {
    let solid = textureLoad(surface_, pixel, 0);
    if (F.planet == 0u) { return solid; }
    let winner = splat_hits[pixel.y * u32(F.width) + pixel.x];
    return max(solid, F.near * bitcast<f32>(winner.y));
}
