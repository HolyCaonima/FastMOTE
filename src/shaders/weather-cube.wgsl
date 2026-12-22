// One orientation for simulation, physical tile borders and height bounds.
fn sphere(p: vec2f, face: u32) -> vec3f {
    switch face {
        case 0u: { return vec3f(1.0, -p.y, -p.x); }
        case 1u: { return vec3f(-1.0, -p.y, p.x); }
        case 2u: { return vec3f(p.x, 1.0, p.y); }
        case 3u: { return vec3f(p.x, -1.0, -p.y); }
        case 4u: { return vec3f(p.x, -p.y, 1.0); }
        default: { return vec3f(-p.x, -p.y, -1.0); }
    }
}
fn cube_coordinates(point: vec3f) -> vec3f {
    let a = abs(point);
    var face = select(0,1,point.x < 0.0);
    var st = vec2f(select(-point.z,point.z,point.x < 0.0), -point.y);
    if (a.y >= max(a.x,a.z)) {
        face = select(2,3,point.y < 0.0);
        st = vec2f(point.x,select(point.z,-point.z,point.y < 0.0));
    } else if (a.z >= a.x) {
        face = select(4,5,point.z < 0.0);
        st = vec2f(select(point.x,-point.x,point.z < 0.0),-point.y);
    }
    return vec3f(st/max(a.x,max(a.y,a.z))*0.5+0.5,f32(face));
}
