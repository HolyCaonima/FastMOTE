// A finite segment in the eye tangent frame, in metres. The same cursor
// serves arbitrary connections, the light scan and clipped camera prefixes.
// Keep the current cell across requests. Never nudge a face by an epsilon.
struct SootPath {
    origin: vec3f,
    d: vec3f,
    inv: vec3f,
    step: vec3f,
    cell: vec3f,
    t: f32,
    end: f32,
    n: u32,
}

fn soot_path(origin: vec3f, dir: vec3f, extent: vec2f) -> SootPath {
    var path: SootPath;
    if (F.plume<=0.0 || F.planet==0u || extent.y<=extent.x) { return path; }
    let lower = F.smoke_site-SMOKE_ORIGIN*SMOKE_SIZE-origin;
    let upper = lower+SMOKE_SIZE;
    let parallel = dir==vec3f(0.0);
    if (any(parallel & ((lower>vec3f(0.0)) | (upper<vec3f(0.0))))) { return path; }
    let inv = 1.0/select(dir,vec3f(1.0),parallel);
    let a = select(min(lower*inv,upper*inv),vec3f(extent.x),parallel);
    let b = select(max(lower*inv,upper*inv),vec3f(extent.y),parallel);
    let entry = max(extent.x,max(a.x,max(a.y,a.z)));
    let end = min(extent.y,min(b.x,min(b.y,b.z)));
    if (end<=entry) { return path; }
    let n = textureDimensions(soot_field).x-1u;
    let pitch = f32(n)/SMOKE_SIZE;
    let d = dir*pitch;
    let at = clamp((dir*entry-lower)*pitch,vec3f(0.0),vec3f(f32(n)));
    let cell = select(floor(at),ceil(at)-1.0,d<vec3f(0.0));
    return SootPath(at-d*entry,d,inv/pitch,sign(d),clamp(cell,vec3f(0.0),vec3f(f32(n-1u))),entry,end,n);
}

// Return mass and its first moment about the supplied ray origin.
// A request ending inside a live cell uses the restricted polynomial.
fn advance_soot(state: ptr<function,SootPath>, stop: f32) -> vec2f {
    let path = *state;
    let distance = min(path.end,stop);
    var t = path.t;
    if (distance<=t) { return vec2f(0.0); }
    let o = path.origin;
    let d = path.d;
    let step = path.step;
    let positive = max(step,vec3f(0.0));
    var cell = path.cell;
    var sum = vec2f(0.0);
    if (F.puff_count!=0u) {
        let pitch = SMOKE_SIZE/f32(path.n);
        sum = puff_chord(o*pitch-SMOKE_ORIGIN*SMOKE_SIZE,d*pitch,vec2f(t,distance));
    }
    for (var i=0u; i<3u*path.n+4u; i++) {
        if (any(cell<vec3f(0.0)) || any(cell>=vec3f(f32(path.n)))) { t=path.end; break; }
        let block = vec3u(cell)/SOOT_BLOCK;
        let side = path.n/SOOT_BLOCK;
        let word = block.x+side*(block.y+side*(block.z/32u));
        let live = (soot_blocks[word] & (1u<<(block.z%32u)))!=0u;
        let face = select((vec3f(block)+positive)*f32(SOOT_BLOCK),cell+positive,live);
        let hit = select(vec3f(path.end+1.0),(face-o)*path.inv,d!=vec3f(0.0));
        let edge = min(hit.x,min(hit.y,hit.z));
        // A null block contributes no mass to any intermediate prefix.
        // Carry its exit to the next request, keeping compact kernels
        // independent of this mask.
        let stop_here = select(path.end,distance,live || F.puff_count!=0u);
        let end = min(stop_here,edge);
        if (live && end>t) {
            sum += integrate_particle(o,d,path.n,t,end);
        }
        t = max(t,end);
        if (edge>end) { break; }
        if (!live) {
            let at = o+d*end;
            cell = select(floor(at),ceil(at)-1.0,d<vec3f(0.0));
        }
        cell = select(cell,face+min(step,vec3f(0.0)),hit<=vec3f(end));
        if (end>=distance) { break; }
    }
    (*state).cell = cell;
    (*state).t = t;
    return sum*F.plume;
}

fn soot_chord(origin: vec3f, direction: vec3f, distance: f32) -> vec2f {
    var path = soot_path(origin,direction,vec2f(0.0,distance));
    return advance_soot(&path,distance);
}
