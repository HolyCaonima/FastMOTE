//! uses weather-dictionary weather-detail
// Compile the warped plume once per simulation step. A scalar vertex
// lattice is shared by view directions and all receivers of self-shadow.
// Store a unit plume, so changing strength while paused is instantaneous.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var smoke : texture_3d<f32>;
@group(0) @binding(2) var level_ : sampler;
@group(0) @binding(3) var grain : texture_3d<f32>;
@group(0) @binding(4) var repeat_ : sampler;
@group(0) @binding(5) var field : texture_storage_3d<r16float,write>;
@group(0) @binding(6) var<storage,read_write> blocks : array<atomic<u32>>;

fn particles(q: vec3f) -> f32 {
    let state = textureSampleLevel(smoke,level_,q,0.0);
    if (state.a <= 0.0001) { return 0.0; }
    let margin = min(q,1.0-q);
    let uv = (q-SMOKE_ORIGIN)*(SMOKE_SIZE*0.71)-state.xyz*0.095-vec3f(0.0,F.smoke_time*0.32,0.0);
    let curl = globe_noise(uv,0.0);
    let warped = textureSampleLevel(smoke,level_,q+(curl.arg-0.5)*0.043,0.0).a;
    let detail = globe_noise(uv*2.67+curl.gba*0.27,0.0).r;
    let amount = mix(state.a,warped,0.76)*smoothstep(0.04,0.68,0.63*curl.r+0.37*detail);
    return 1.32*amount*smoothstep(0.0,0.10,min(margin.x,min(margin.y,margin.z)));
}

@compute @workgroup_size(4,4,4)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(field);
    if (any(id>=size)) { return; }
    let cells = size.x-1u;
    let v = particles(vec3f(id)/f32(cells));
    textureStore(field,id,vec4f(v));
    if (v<=0.0) { return; }
    // A shared vertex marks every incident block, including the other
    // seven blocks at a corner. Never infer emptiness from centre probes.
    let lo = (max(id,vec3u(1u))-1u)/SOOT_BLOCK;
    let hi = min(id,vec3u(cells-1u))/SOOT_BLOCK;
    let side = cells/SOOT_BLOCK;
    for (var k=lo.z; k<=hi.z; k++) {
        for (var j=lo.y; j<=hi.y; j++) {
            for (var i=lo.x; i<=hi.x; i++) {
                atomicOr(&blocks[i+side*(j+side*(k/32u))],1u<<(k%32u));
            }
        }
    }
}
