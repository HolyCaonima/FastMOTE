// Access the same hierarchy from the view, sun and smoke integrals.
// Use an upper level's address directly when the entire finer window
// exists. Child links and conservative masks also work from any root.
fn tree_find(rel: vec3f, first: u32, last_level: u32) -> vec3u {
    // Repeatedly doubling a root fraction loses millimetres near a fine
    // boundary. Read octants from the integer world address instead.
    let shift = firstLeadingBit(u32(tree_size(first)/F.unit));
    let point = F.eye_at + vec3i(floor((rel+F.eye_rest)/F.unit));
    let base = (F.eye_at >> vec3u(shift)) & vec3i(select(-2,-1,first==0u));
    let local = (point >> vec3u(shift)) - base + 8;
    if (any(local < vec3i(0)) || any(local >= vec3i(16))) { return vec3u(NO_CHILD,7u,PAGE_NONE); }
    var cell = tree_id(vec3u(local),first);
    for (var l = first; l <= last_level; l++) {
        let which = (vec3u(point) >> vec3u(shift-1u-(l-first))) & vec3u(1u);
        let k = which.x + 2u * which.y + 4u * which.z;
        let bits = (weather_nodes[cell].support >> (3u + 3u*k)) & 7u;
        let links = weather_nodes[cell].child;
        let child = links & 65535u;
        if (bits == 0u || child == 65535u || l == last_level) { return vec3u(cell,bits,links>>16u); }
        cell = child + k;
    }
    return vec3u(NO_CHILD,7u,PAGE_NONE);
}

// For a point rejection we need only one conservative support mask.
// Each 16-cell window covers at least six cells in either direction,
// including the two-cell snap. Address the finest guaranteed window
// directly. Keep the full walk for links and inherited coefficients.
fn tree_support(rel: vec3f, finest: u32) -> u32 {
    let radius = max(tree_max(rel),tree_size(finest));
    let level = u32(clamp(floor(log2(6.0*TREE_ROOT/radius)),0.0,f32(finest)));
    let s = tree_size(level);
    let q = (rel-tree_origin(level,s))*(2.0/s);
    if (any(q<vec3f(0.0)) || any(q>=vec3f(32.0))) { return 7u; }
    let child = vec3u(q);
    let k = (child.x&1u)+2u*(child.y&1u)+4u*(child.z&1u);
    let index = tree_id(child>>vec3u(1u),level);
    return (weather_nodes[index].support>>(3u+3u*k))&7u;
}

// Reject a whole chord only if its endpoints are in the same convex
// support box. At an octant boundary use the union on the owning node.
fn chord_support(mid: vec3f, diff: vec3f) -> u32 {
    let radius = tree_max(abs(mid)+0.5*abs(diff));
    let size = max(tree_size(5u),max(radius/6.0,tree_max(diff)));
    let level = u32(clamp(floor(log2(TREE_ROOT/size)),0.0,5.0));
    let s = tree_size(level);
    let centre = (mid-tree_origin(level,s))*(2.0/s);
    let a = floor(centre-abs(diff)/s);
    let b = floor(centre+abs(diff)/s);
    if (any(a<vec3f(0.0)) || any(b>=vec3f(32.0))) { return 3u; }
    let p = vec3u(a);
    let cell = p>>vec3u(1u);
    if (any(cell!=(vec3u(b)>>vec3u(1u)))) { return 3u; }
    let support = weather_nodes[tree_id(cell,level)].support;
    let k = (p.x&1u)+2u*(p.y&1u)+4u*(p.z&1u);
    return select(support,support>>(3u+3u*k),all(a==b))&3u;
}
