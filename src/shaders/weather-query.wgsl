// A parent vertex lattice has half the linear resolution of its child.
// Coordinates are in the child's node units, with one node spanning two
// Q1 cells. The last row of vertices is a guard between packed windows.
fn optical_vertex(q: vec3f, level: u32) -> vec2f {
    let uvw = (vec3f(field_offset(level))+0.5+q)/vec3f(textureDimensions(medium_atlas));
    return textureSampleLevel(medium_atlas,repeat_,uvw,0.0).xy;
}

// Diagnostic point lookup into the same shared vertices used by the chord.
// Outside the resolved footprint only the procedural source is authoritative.
fn tree_water(p: vec3f, footprint: f32) -> vec2f {
    let rel = globe_rel(p);
    let level = water_level(rel,vec3f(0.0));
    let s = tree_size(level);
    if (s>min(32.0,0.25*min(F.cloud_depth,F.fog_depth))) { return planet_media(p,footprint); }
    return optical_vertex(2.0*(rel-tree_origin(level,s))/s,level);
}
