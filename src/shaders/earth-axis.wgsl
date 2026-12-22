// Keep the original landing meridian through (1, 0, -4) at 104.03624 E.
// North is +Y. The east tangent crossed with north points out of Earth.
const GREENWICH = vec2f(15.0,8.0)/17.0;
const EAST_90 = vec2f(8.0,-15.0)/17.0;

fn earth_angles(n: vec3f) -> vec2f {
    let radial = length(n.xz);
    if (radial<1e-10) { return vec2f(0.0,select(-1.570796327,1.570796327,n.y>0.0)); }
    return vec2f(atan2(dot(n.xz,EAST_90),dot(n.xz,GREENWICH)),atan2(n.y,radial));
}

fn earth_direction(angles: vec2f) -> vec3f {
    let h = (cos(angles.x)*GREENWICH+sin(angles.x)*EAST_90)*cos(angles.y);
    return vec3f(h.x,sin(angles.y),h.y);
}
