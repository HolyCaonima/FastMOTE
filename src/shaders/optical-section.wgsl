// The fine section shows a pixel-wide average as transmission over
// hundreds of metres. Budget the displayed depth, not the short chord.
const SECTION_METRES = vec2f(280.0,360.0);
fn section_water(mid: vec3f, diff: vec3f) -> vec4f {
    let allowance = 0.001*length(diff)/max(SECTION_METRES.x,SECTION_METRES.y);
    return water_chord(mid,diff,water_level(mid,diff),allowance,3u);
}
