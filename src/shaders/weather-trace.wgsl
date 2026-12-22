//! uses light air sky optical-profile weather-space weather-page-grid weather-dictionary weather-detail weather-pages weather-cube weather-virtual weather-globe weather-local weather-shadow optical-phase optical-incident weather-tree weather-find optical-polynomial optical-water optical-leaf optical-puff optical-particle optical-soot optical-segment optical-shell optical-sun optical-direct optical-query
// A queue of arbitrary world connections against the live planetary snapshot.
@group(0) @binding(0) var<uniform> F: Frame;
@group(0) @binding(1) var grain: texture_3d<f32>;
@group(0) @binding(2) var repeat_: sampler;
@group(0) @binding(3) var world: texture_3d<f32>;
@group(0) @binding(4) var climate: texture_2d<f32>;
@group(0) @binding(5) var<uniform> page_table: array<vec4i,PAGE_SLOTS>;
@group(0) @binding(6) var<storage,read> weather_nodes: array<MediumNode>;
@group(0) @binding(7) var medium_atlas: texture_3d<f32>;
@group(0) @binding(8) var<storage,read> envelopes: array<OpticalBounds>;
@group(0) @binding(9) var soot_field: texture_3d<f32>;
@group(0) @binding(10) var<storage,read> soot_blocks: array<u32>;
@group(0) @binding(11) var opacity: texture_3d<f32>;
@group(0) @binding(12) var through: texture_2d<f32>;
@group(0) @binding(13) var many: texture_2d<f32>;
@group(0) @binding(14) var level_: sampler;
@group(0) @binding(15) var<storage,read> queries: array<OpticalQuery>;
@group(0) @binding(16) var<storage,read_write> responses: array<OpticalResult>;
@group(0) @binding(17) var incident_light: texture_3d<f32>;

@compute @workgroup_size(32)
fn main(@builtin(global_invocation_id) id: vec3u) {
    if (id.x>=min(arrayLength(&queries),arrayLength(&responses))) { return; }
    responses[id.x]=trace_optics(queries[id.x]);
}
