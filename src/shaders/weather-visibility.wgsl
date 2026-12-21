// WHY: allow the planet and the valley to cast shadows through both parts of the volume.
// Each sun chart holds only its ring of terrain. Average shadow along the slab:
// a single comparison gave a comb of bright lines in a shaft of low sunlight.
fn lit_fraction(rel: vec3f, delta: vec3f) -> f32 {
    if ((F.flags & NO_SHADOWS) != 0u || F.weather_sun.y < -0.05) { return 1.0; }
    var lit = 1.0;
    for (var i = 0u; i < min(SUN_CHARTS, textureNumLayers(depths)); i++) {
        let c = charts[i];
        if (c.half_ == 0.0) { continue; }
        let p = on_chart(c, rel);
        if (any(p.xy < vec2f(0.0)) || any(p.xy > vec2f(1.0)) || p.z >= 1.0) { continue; }
        let step_ = vec3f(dot(delta, c.right), dot(delta, c.up), dot(delta, c.towards)) / (2.0 * c.half_);
        var blocked = 0.0;
        for (var j = 0u; j < 4u; j++) {
            let q = p + (f32(j) * 0.25 - 0.375) * step_;
            blocked += 0.25 * textureSampleCompareLevel(depths, nearer, q.xy, i, max(0.00001, q.z + 0.65 / f32(SUN_SIZE)));
        }
        lit = min(lit, 1.0 - blocked);
        if (lit == 0.0) { break; }
    }
    return lit;
}
