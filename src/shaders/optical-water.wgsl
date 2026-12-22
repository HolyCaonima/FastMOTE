// Accumulate averages on the original chord, including the Jacobian
// of each clipped piece. Parent and child cover disjoint intervals.
fn water_piece(o: vec3f, d: vec3f, level: u32, a: f32, b: f32) -> vec2f {
    let u = o+d*(0.5*(a+b));
    let integral = q1_moments(medium_atlas,u,d*(b-a),field_offset(level));
    return (b-a)*max(vec2f(0.0),integral.xy);
}

fn water_bound(e: OpticalBounds, span: f32, delta: vec3f, both: bool, channel: u32) -> f32 {
    if (channel == CLOUD_BIT) { return span*e.peak.x; }
    if (channel == MIST_BIT) { return span*e.peak.y; }
    let uniform_ = span*(e.peak.x+e.peak.y);
    if (span==0.0 || abs(delta.z)<1e-6*span) { return uniform_; }
    let v = select(e.axis.x,e.axis.w,both);
    return min(uniform_,span*(v+dot(abs(delta.xy),e.axis.yz))/abs(delta.z));
}

// A level is snapped to pairs of cells. The next bit of the fixed
// point eye tells us which of the two possible parent windows covers it.
fn water_parent(i: vec3u, bit: u32) -> vec3u {
    // The root snaps in single cells. Its children already use that grid.
    let offset = (vec3u(F.eye_at)>>vec3u(bit))&vec3u(1u);
    let root = firstLeadingBit(u32(TREE_ROOT/F.unit));
    return (i>>vec3u(1u))+4u+select(offset,vec3u(0u),bit==root);
}

// Pieces with the same key share one polynomial, even if several finer
// nodes were used to certify them. Evaluate the merged chord only once.
fn parent_piece(start: vec3f, diff: vec3f, key: u32, a: f32, b: f32) -> vec2f {
    let level = key/4096u-1u;
    let pitch = 0.5*tree_size(level);
    return water_piece((start-tree_origin(level,2.0*pitch))/pitch,diff/pitch,level,a,b);
}

// xy mean coefficients, z absolute optical error against the requested
// decoded lattice, w deepest accepted jump. Negative z requests a fresh
// procedural evaluation. The budget is apportioned by chord length.
fn water_chord(mid: vec3f, diff: vec3f, level: u32, tolerance: f32, channel: u32) -> vec4f {
    let s = tree_size(level);
    let origin = tree_origin(level,s);
    let d = diff/s;
    let a = (mid-origin)/s - 0.5*d;
    let b = a+d;
    let fallback = vec4f(0.0,0.0,-1.0,0.0);
    if (any(min(a,b)<vec3f(0.0)) || any(max(a,b)>=vec3f(15.0))) { return fallback; }
    let length_m = length(diff);
    let bit = firstLeadingBit(u32(s/F.unit))+1u;
    let step = sign(d);
    let inv = 1.0/select(vec3f(1.0),d,d!=vec3f(0.0));
    var cell = select(floor(a),ceil(a)-1.0,d<vec3f(0.0));
    var begin = 0.0;
    var value = vec2f(0.0);
    var error = 0.0;
    var jump = 0u;
    var pending = NO_CHILD;
    var left = 0.0;
    for (var i=0u; i<16u; i++) {
        let face = cell+max(step,vec3f(0.0));
        let hit = select(vec3f(2.0),(face-a)*inv,step!=vec3f(0.0));
        let end = min(1.0,min(hit.x,min(hit.y,hit.z)));
        if (end<=begin || any(cell<vec3f(0.0)) || any(cell>=vec3f(15.0))) { return fallback; }
        let index = vec3u(cell);
        var ancestor = water_parent(index,bit);
        let parent = tree_id(ancestor,level-1u);
        let base = weather_nodes[parent].child & 65535u;
        let span = length_m*(end-begin);
        let allowance = tolerance*(end-begin);
        var key = NO_CHILD;
        var fine = false;
        if (base==65535u) {
            // No refinement means the restricted parent is the field.
            key = tree_id(index,level);
        } else {
            let id = base+(index.x&1u)+2u*(index.y&1u)+4u*(index.z&1u);
            let e = envelopes[id];
            if (channel==3u && s>=8.0 && span*(e.peak.x+e.peak.y)>0.001) { return fallback; }
            if (channel==3u && s>=8.0 && all(e.maximum==vec2f(0.0)) &&
                weather_nodes[id].water!=0u) { return fallback; }
            if (any(e.maximum>vec2f(0.0))) {
                // Only a visibility query spanning both faces may use
                // cancellation at the exit. Views require every prefix.
                let both = channel==0u && abs(d.z)*(end-begin)>=1.0;
                var cost = water_bound(e,span,diff*(end-begin),both,channel);
                fine = cost>allowance;
                if (!fine) {
                    key = id;
                    // The same clipped piece is contained in each ancestor.
                    // Sum adjacent residual bounds on that piece. Never use
                    // the opposite-face bound on a partial ancestor.
                    for (var l=level-1u; l>TREE_FINE; l--) {
                        let owner = tree_id(ancestor,l);
                        let delta = envelopes[owner].peak;
                        let rate = select(delta.x+delta.y,select(delta.x,delta.y,channel==MIST_BIT),
                                          channel==CLOUD_BIT || channel==MIST_BIT);
                        let next = cost+span*rate;
                        if (next>allowance) { break; }
                        cost = next;
                        key = owner;
                        ancestor = water_parent(ancestor,bit+level-l);
                    }
                    error += cost;
                    jump = max(jump,level-key/4096u+1u);
                }
            }
        }
        if (key!=pending) {
            if (pending!=NO_CHILD) { value += parent_piece(mid-0.5*diff,diff,pending,left,begin); }
            pending = key;
            left = begin;
        }
        if (fine) {
            // A chord meets at most three internal planes. Reuse each
            // shared endpoint exactly, including negative and tied axes.
            let split = select(vec3f(2.0),(cell+0.5-a)*inv,step!=vec3f(0.0));
            var l = begin;
            for (var j=0u; j<4u; j++) {
                let next = select(vec3f(end),split,split>vec3f(l));
                let h = min(end,min(next.x,min(next.y,next.z)));
                value += water_piece(2.0*a,2.0*d,level,l,h);
                l = h;
                if (h>=end) { break; }
            }
        }
        if (end>=1.0) {
            if (pending!=NO_CHILD) { value += parent_piece(mid-0.5*diff,diff,pending,left,end); }
            return vec4f(value,error,f32(jump));
        }
        cell += select(vec3f(0.0),step,hit<=vec3f(end));
        begin = end;
    }
    return fallback;
}

// The generator is not band limited. Only compile sufficiently resolved
// footprints, and leave narrow banks to the exact support clipper.
fn water_level(mid: vec3f, diff: vec3f) -> u32 {
    let radius = tree_max(abs(mid)+0.5*abs(diff));
    let need = max(max(0.25,radius*0.2),tree_max(diff)*0.35);
    return u32(clamp(floor(log2(TREE_ROOT/need)),f32(TREE_FINE+1u),f32(TREE_LEVELS-1u)));
}

// Coarse nodes are useful beyond the resolved bandwidth only if the
// parent integral is stable against both the child vertices and the
// independent centre probes. A zero lattice never certifies a vacuum.
fn coarse_chord(mid: vec3f, diff: vec3f, level: u32, tolerance: f32, channel: u32) -> vec4f {
    let fallback = vec4f(0.0,0.0,-1.0,0.0);
    let s = tree_size(level);
    let d = diff/s;
    let p = (mid-tree_origin(level,s))/s-0.5*d;
    if (any(min(p,p+d)<vec3f(0.0)) || any(max(p,p+d)>=vec3f(15.0))) { return fallback; }
    let step = sign(d);
    let inv = 1.0/select(vec3f(1.0),d,d!=vec3f(0.0));
    var cell = select(floor(p),ceil(p)-1.0,d<vec3f(0.0));
    let m = select(vec2f(1.0),vec2f(f32(channel==CLOUD_BIT),f32(channel==MIST_BIT)),
                   channel==CLOUD_BIT || channel==MIST_BIT);
    let span = length(diff);
    let o = (mid-0.5*diff-tree_origin(level-1u,2.0*s))/s;
    var sum = vec2f(0.0);
    var error = 0.0;
    var a = 0.0;
    for (var i=0u; i<16u; i++) {
        let edge = cell+max(step,vec3f(0.0));
        let next = select(vec3f(2.0),(edge-p)*inv,step!=vec3f(0.0));
        let b = min(1.0,min(next.x,min(next.y,next.z)));
        if (b<=a || any(cell<vec3f(0.0)) || any(cell>=vec3f(15.0))) { return fallback; }
        let id = tree_id(vec3u(cell),level);
        let e = envelopes[id];
        // An opposite-face cancellation is valid for total visibility
        // alone. The camera must certify every prefix up to a cut.
        let ds = span*(b-a);
        let cost = water_bound(e,ds,diff*(b-a),channel==0u && abs(d.z)*(b-a)>=1.0,channel);
        if (cost>tolerance*(b-a) || dot(e.maximum,m)<=0.0) { return fallback; }
        let range_ = unpack2x16float(weather_nodes[id].range_);
        if (range_.x<=0.0 || (range_.y-range_.x)*span>2.0*tolerance) { return fallback; }
        let value = water_piece(o,d,level-1u,a,b);
        let mean = unpack2x16float(weather_nodes[id].water);
        if (dot(abs(value-(b-a)*mean),m)*span>tolerance*(b-a) || dot(value,m)<=0.0) { return fallback; }
        error += cost;
        sum += value;
        if (b>=1.0) { return vec4f(sum,error,1.0); }
        cell += select(vec3f(0.0),step,next<=vec3f(b));
        a = b;
    }
    return fallback;
}

// The same eligibility rule for views, sun, sky and contact. Bandwidth
// limits the fine reconstruction. Coarser intervals may still be integrated.
fn bounded_water(mid: vec3f, diff: vec3f, channel: u32, tolerance: f32) -> vec4f {
    let level = water_level(mid,diff);
    let size = tree_size(level);
    let both = min(F.cloud_depth,F.fog_depth);
    let depth = select(both,select(F.cloud_depth,F.fog_depth,channel==MIST_BIT),
                       channel==CLOUD_BIT || channel==MIST_BIT);
    let band = select(0.25,0.125,channel==CLOUD_BIT)*depth;
    if (size<=band && depth>=24.0 && size<=select(32.0,128.0,channel==CLOUD_BIT)) {
        return water_chord(mid,diff,level,tolerance,channel);
    }
    return coarse_chord(mid,diff,level,tolerance,channel);
}

fn resident_water(mid: vec3f, diff: vec3f, channel: u32) -> vec4f {
    let tolerance = select(0.0004,0.00018*F.weather_step,channel==3u);
    return bounded_water(mid,diff,channel,tolerance);
}
