//! uses optical-puff earth-axis weather-space weather-page-grid weather-dictionary weather-detail weather-pages weather-cube weather-virtual weather-tree weather-find optical-polynomial optical-water optical-section
// Cut the active octrees vertically through the eye. Both panels use the
// same links as the ray integrals. The larger section covers 12 km, the
// smaller 12 m. Leave the rest of the live view visible while flying.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var<storage,read> weather_nodes : array<MediumNode>;
@group(0) @binding(2) var picture : texture_storage_2d<rgba16float,write>;

@group(0) @binding(3) var<uniform> page_table : array<vec4i,PAGE_SLOTS>;
@group(0) @binding(4) var world : texture_3d<f32>;
@group(0) @binding(5) var grain : texture_3d<f32>;
@group(0) @binding(6) var repeat_ : sampler;
@group(0) @binding(7) var medium_atlas : texture_3d<f32>;
@group(0) @binding(8) var<storage,read> envelopes : array<OpticalBounds>;
@group(0) @binding(9) var plume_field : texture_3d<f32>;

// From orbit show the pinned climate and the resident weather columns.
// The coloured lines follow actual cube tiles and physical brick scales.
fn page_map(uv: vec2f, regional: bool, pixels: f32) -> vec3f {
    let up = -normalize(F.middle);
    var n = up;
    var grid = 0.0;
    var ink = vec3f(0.09,0.32,0.46);
    if (regional) {
        n = normalize(page_focus()+262144.0*(uv.y*F.weather_north-uv.x*F.weather_east));
        let page = column_page(n);
        if (page!=PAGE_NONE) {
            let rank = page>>8u;
            let s = page_width(rank);
            let d = abs(fract(n*PAGE_RADIUS/s)-0.5);
            let line = (0.5-max(d.x,max(d.y,d.z)))*s*pixels/262144.0;
            grid = 1.0-smoothstep(0.06,0.65,line);
            ink = mix(vec3f(0.04,0.85,0.8),vec3f(1.0,0.47,0.12),f32(rank)/3.0);
        }
    } else {
        let arc = uv*6.2831853;
        // Greenwich in the middle. Keep Earth fixed when the eye moves.
        n = earth_direction(arc);
        let d = abs(fract(cube_coordinates(n).xy*6.0)-0.5);
        grid = 1.0-smoothstep(0.0,0.035,0.5-max(d.x,d.y));
    }
    let air = air_column(n);
    var total = air.x+air.y;
    if (regional) { total += 2.0*virtual_column(n,256.0,true).w; }
    var c = mix(vec3f(0.006,0.017,0.047),vec3f(0.022,0.31,0.48),smoothstep(0.17,0.64,total));
    c = mix(c,vec3f(0.82,0.91,0.99),smoothstep(0.49,1.0,total+0.37*air.g));
    var mark = abs(uv)*pixels;
    if (!regional) {
        // Blue to cyan on the sea, sand to green on land. Preserve the
        // coastline even where a humid column would saturate a white ramp.
        let wet = smoothstep(0.21,0.76,total);
        let sea = mix(vec3f(0.003,0.009,0.045),vec3f(0.011,0.25,0.45),wet);
        let land = mix(vec3f(0.48,0.25,0.076),vec3f(0.016,0.25,0.07),wet);
        let high = mix(land,vec3f(0.81,0.76,0.64),smoothstep(750.0,4800.0,air.a));
        c = mix(sea,high,smoothstep(0.0,15.0,air.a));
        let delta = uv-earth_angles(up)/6.2831853;
        mark = abs(vec2f(fract(delta.x+0.5)-0.5,delta.y))*pixels;
    }
    c = mix(c,ink,grid*0.7);
    if (min(mark.x,mark.y)<0.75 && max(mark.x,mark.y)<6.0) { return vec3f(1.7); }
    return c;
}

fn section(at: vec2f, span: f32, pixels: f32) -> vec3f {
    let up = -normalize(F.middle);
    let forward = normalize(cross(up,F.right));
    let axis = select(-forward,forward,dot(forward,F.ahead) >= 0.0);
    let rel = span * (axis*at.x + up*at.y);
    let hit = tree_find(rel,0u,TREE_LEVELS-1u);
    var colour = vec3f(0.006,0.012,0.024);
    if (hit.x != NO_CHILD) {
        let cell = weather_nodes[hit.x];
        var d = unpack2x16float(cell.water);
        var smoke_ = unpack2x16float(cell.soot).x;
        // The fine section displays pixel-wide horizontal chords through
        // the live field. Orange follows the compiled warped plume.
        if (span<20.0) {
            let delta = axis*(span/pixels);
            let path = section_water(rel,delta);
            if (path.z>=0.0) { d = path.xy; }
            smoke_ = 0.0;
            let uvw = SMOKE_ORIGIN+(weather_vector(rel)-F.smoke_site)/SMOKE_SIZE;
            if (F.plume>0.0 && all(uvw>=vec3f(0.0)) && all(uvw<=vec3f(1.0))) {
                let n = f32(textureDimensions(plume_field).x);
                smoke_ = F.plume*(textureSampleLevel(plume_field,repeat_,(uvw*(n-1.0)+0.5)/n,0.0).x+
                                 puff_at((uvw-SMOKE_ORIGIN)*SMOKE_SIZE));
            }
        }
        let depth = hit.x/4096u;
        let edge = tree_size(depth);
        let q = fract((rel+tree_offset(edge))/edge);
        let line = min(q,1.0-q)*edge*pixels/span;
        let grid = (1.0-smoothstep(0.15,0.95,min(line.x,min(line.y,line.z)))) *
                   smoothstep(2.0,8.0,edge*pixels/span);
        let tint = vec3f(0.028,0.072,0.11) * select(0.33,1.0,hit.y!=0u);
        let water = 1.0-exp(-d*SECTION_METRES);
        colour += vec3f(0.045,0.23,0.83) * water.x;
        colour += vec3f(0.003,0.28,0.115) * water.y;
        colour = mix(colour,vec3f(1.4,0.24,0.018),1.0-exp(-smoke_*10.0));
        colour = mix(colour,tint,0.06+0.72*grid);
    }
    let mark = abs(at)*pixels;
    if ((min(mark.x,mark.y)<0.8 && max(mark.x,mark.y)<6.0) || length(mark)<1.9) {
        colour = vec3f(1.4);
    }
    return colour;
}

@compute @workgroup_size(8,8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let side = floor(min(0.42*F.width,0.78*F.height));
    let height = floor(side*0.5);
    let xy = vec2f(id.xy) - vec2f(F.width-side-16.0,16.0);
    if (xy.x<0.0 || xy.x>=side || xy.y<0.0 || xy.y>=2.0*height+8.0) { return; }
    let close = xy.y >= height+8.0;
    let v = xy.y-select(0.0,height+8.0,close);
    if (v>=height) { return; }
    let p = vec2f(xy.x+0.5,0.5*height-v-0.5)/side - vec2f(0.2,0.0);
    var c = vec3f(0.0);
    if (weather_on()) { c = section(p,select(12000.0,12.0,close),side); }
    else { c = page_map(p-vec2f(0.3,0.0),close,side); }
    if (min(min(xy.x,side-xy.x-1.0),min(v,height-v-1.0)) < 1.0) { c = vec3f(0.11,0.16,0.22); }
    textureStore(picture,id.xy,vec4f(c/(1.15*max(F.exposure,1e-8)),0.0));
}
