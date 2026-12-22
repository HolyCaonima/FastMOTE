// Both camera and sun walk the same compact support. The input interval
// is in metres and starts at the receiver. Return depth and its moment
// relative to that receiver, before weighting by the incoming light.
fn soot_chord(origin: vec3f, direction: vec3f, distance: f32) -> vec2f {
    let n = f32(textureDimensions(soot_field).x-1u);
    let o = saturate(SMOKE_ORIGIN+(origin-F.smoke_site)/SMOKE_SIZE)*n;
    let d = direction*(n/SMOKE_SIZE);
    let inv = 1.0/select(vec3f(1.0),d,d!=vec3f(0.0));
    let step = sign(d);
    let positive = max(step,vec3f(0.0));
    var cell = select(floor(o),ceil(o)-1.0,d<vec3f(0.0));
    var t = 0.0;
    var sum = vec2f(0.0);
    // Each iteration consumes at least one plane or finishes. A negative
    // direction can enter on the far face exactly.
    for (var i=0u; i<3u*u32(n)+4u; i++) {
        if (any(cell<vec3f(0.0)) || any(cell>=vec3f(n))) { break; }
        let block = vec3u(cell)/8u;
        let live = (soot_blocks[block.x+block.y*(u32(n)/8u)] & (1u<<block.z))!=0u;
        let face = select((vec3f(block)+positive)*8.0,cell+positive,live);
        let hit = select(vec3f(distance+1.0),(face-o)*inv,d!=vec3f(0.0));
        let end = min(distance,min(hit.x,min(hit.y,hit.z)));
        if (live && end>t) {
            let h = end-t;
            let mid = 0.5*(t+end);
            let integral = q1_moments(soot_field,o+d*mid,d*h,vec3u(0));
            let mass = max(0.0,h*integral.x);
            sum += vec2f(mass,clamp(mass*mid+h*h*integral.z,mass*t,mass*end));
        }
        if (end>=distance) { break; }
        if (!live) {
            let at = o+d*end;
            cell = select(floor(at),ceil(at)-1.0,d<vec3f(0.0));
        }
        cell = select(cell,face+min(step,vec3f(0.0)),hit<=vec3f(end));
        t = max(t,end);
    }
    return sum*F.plume;
}
