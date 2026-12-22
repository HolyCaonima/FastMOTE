// Disk pages store unsigned words in two filterable byte channels.
// Recombine after linear filtering. Two neighbours on each edge belong
// to the tile, so a filter can never reach a recycled physical slot.
@group(0) @binding(11) var land_atlas : texture_2d_array<f32>;
const SURVEY_LAST = 14u;
fn read_land(w: Window, t: vec2f) -> f32 {
    let tile = vec2i(floor(t/240.0));
    let slot = tile_slot(w,tile);
    let tag = tile_tag(w,tile,slot);
    if (tag==0u || (tag&0x80000000u)!=0u) { return -1.0; }
    if ((tag&0x40000000u)!=0u) { return 0.0; }
    let origin = vec2i(slot%4,(slot/4)%4)*244;
    let uv = (vec2f(origin-tile*240+2)+t)/976.0;
    return dot(textureSampleLevel(land_atlas,earth_filter,uv,slot/16,0.0).rg,vec2f(255.0,65280.0));
}

fn world_height(uv: vec2f, fine: bool) -> f32 {
    let lat = abs(uv.y-0.5)*180.0;
    if (lat>=84.0) { return elevation_at(uv); }
    let t = vec2f(fract(uv.x),1.0-uv.y)*vec2f(21600.0,10800.0);
    var raw = -1.0;
    if (fine) { raw = read_land(global_window(true),4.0*t); }
    if (raw<0.0) { raw = read_land(global_window(false),t); }
    if (raw<0.0) { return elevation_at(uv); }
    let z = (raw-32768.0)*0.5;
    if (lat<80.0) { return z; }
    return mix(z,elevation_at(uv),smoothstep(80.0,84.0,lat));
}

// Local east, north and up at 104 E, 36 N. Subtract the origin in integer
// steps. Subtracting two longitudes after atan2 loses detail on steep slopes.
fn survey_offset(s: Spot) -> vec2f {
    let centre = vec3i(320832358,958663640,-1279888017);
    let p = vec3f(s.at-centre)*STEP+s.rest;
    if (dot(p,p)>180000.0*180000.0) { return vec2f(1e6); }
    let e = dot(p,vec3f(-0.969988886,0.0,-0.243149257));
    let n = dot(p,vec3f(-0.142919548,0.809016994,0.570145162));
    let d = RADIUS+dot(p,vec3f(0.196711881,0.587785252,-0.784737493));
    let meridian = d*0.809016994-n*0.587785252;
    let extra = e*e/(length(vec2f(e,meridian))+meridian);
    let a = vec2f(e/meridian, (0.587785252*extra-n)/(d+0.809016994*extra));
    return a*(1.0-a*a/3.0)*206264.80625;
}

fn survey_weight(delta: vec2f) -> f32 {
    return 1.0-smoothstep(3150.0,3504.0,max(abs(delta.x),abs(delta.y)));
}

fn local_height(delta: vec2f, mip: u32) -> f32 {
    let raw = read_land(local_window(mip),(delta+3600.5)/f32(1u<<mip));
    if (raw<0.0) { return -1.0; }
    return 1024.0 + raw*0.0625;
}

fn surveyed(s: Spot, delta: vec2f, weight: f32, level: u32) -> f32 {
    var h = -1.0;
    if (weight>0.0 && level>=10u) {
        // An unreadable page falls back through the regional pyramid.
        for (var mip=SURVEY_LAST-level; mip<=4u; mip++) {
            h = local_height(delta,mip);
            if (h>=0.0) { break; }
        }
    }
    if (weight==1.0 && h>=0.0) { return h; }
    let global_h = world_height(earth_uv(metres(s)),level>=9u);
    if (h<0.0) { return global_h; }
    return mix(global_h,h,weight);
}

fn surface_height(s: Spot) -> f32 {
    let delta = survey_offset(s);
    let h = surveyed(s,delta,survey_weight(delta),SURVEY_LAST);
    if (h < 0.0) { return min(-1.0,elevation(s)); }
    return h;
}

// Use the measured gradient to decide where unresolved crags belong.
// The regional slope spans about 450 m. Farther out use the global grid.
fn relief_at(s: Spot) -> f32 {
    let delta = survey_offset(s);
    let weight = survey_weight(delta);
    var slope = 0.0;
    let have_slope = weight>0.0 && local_height(delta,3u)>=0.0;
    if (weight < 1.0 || !have_slope) {
        let uv = earth_uv(metres(s));
        let step_ = vec2f(1.0/86400.0,1.0/43200.0);
        let x = vec2f(step_.x,0.0);
        let y = vec2f(0.0,step_.y);
        let east = world_height(uv+x,true)-world_height(uv-x,true);
        let north = world_height(uv+y,true)-world_height(uv-y,true);
        slope = length(vec2f(east/max(0.1,sin(uv.y*3.14159265)),north))/926.6;
    }
    if (have_slope) {
        let x = vec2f(8.0,0.0);
        let lo = vec2f(local_height(delta-x,3u),local_height(delta-x.yx,3u));
        let hi = vec2f(local_height(delta+x,3u),local_height(delta+x.yx,3u));
        if (any(min(lo,hi)<vec2f(0.0))) { return smoothstep(0.012,0.19,slope); }
        let east = hi.x-lo.x;
        let north = hi.y-lo.y;
        slope = mix(slope,length(vec2f(east/400.0,north/494.2)),weight);
    }
    return smoothstep(0.012,0.19,slope);
}

fn land_at(s: Spot) -> Land { return Land(relief_at(s), arid_at(s), 0.0, 0.0, rock_kind(s), 99u, 99u); }
