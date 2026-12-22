//! uses weather-space optical-polynomial optical-puff optical-particle optical-soot
// A sun-aligned prefix covers the entire rotating box. Store cumulative
// depth even behind the box so that distant receivers see the whole plume.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var soot_field : texture_3d<f32>;
@group(0) @binding(2) var<storage,read> soot_blocks : array<u32>;
@group(0) @binding(3) var optical : texture_storage_3d<rgba16float,write>;

@compute @workgroup_size(8,8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(optical).xy;
    if (any(id.xy>=size)) { return; }
    let uv = (vec2f(id.xy)+0.5)/vec2f(size)-0.5;
    let basis = solar_basis();
    let extent = plume_extent(basis);
    let start = plume_centre()+basis*(vec3f(uv,0.5)*extent);
    var line = soot_path(start,-F.weather_sun,vec2f(0.0,extent.z));
    var total = 0.0;
    for (var i=0u; i<PLUME_PLANES; i++) {
        var value: vec4f;
        for (var j=0u; j<4u; j++) {
            let edge = f32(4u*i+j+1u)*(extent.z/f32(4u*PLUME_PLANES));
            if (line.t<edge && line.t<line.end) { total += advance_soot(&line,edge).x; }
            value[j] = total;
        }
        textureStore(optical,vec3u(id.xy,i),value);
    }
}
