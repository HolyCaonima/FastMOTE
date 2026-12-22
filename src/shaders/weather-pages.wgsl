// Two dependent octaves collapse to a single filterable vector. The
// remaining octaves depend on height, the wind and the pixel footprint.
fn weather_band(p: vec3f, footprint: f32) -> vec4f {
    let uv = p / 1048576.0;
    let front = globe_noise(uv,0.0);
    let curl = (front.gba - 0.5) * 0.18;
    let band = globe_noise(uv*4.0+curl,log2(max(1.0,footprint/2048.0)));
    return vec4f(band.agr,0.27*(front.r-0.5)+0.23*(band.r-0.5));
}
