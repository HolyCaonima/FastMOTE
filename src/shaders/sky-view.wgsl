// WHY: the same sky and solar disc over splats and over the fog test valley.
// A ray keeps the same angular address and height curve across every
// interval. Compute both before entering the optical integration loop.
fn haze_address(uv: vec2f, mu: f32) -> vec4f {
    var at = uv;
    if (angular_sky()) { at = inset(haze_screen(uv,false),vec2f(textureDimensions(added).xy)); }
    return vec4f(at,haze_curve(mu));
}
fn haze_at(light: vec3f, address: vec4f, away: f32) -> vec3f {
    let x = sqrt(saturate((away-F.haze_near)*address.z));
    let s = f32(HAZE_SLICES)*x/(1.0+address.w*(1.0-x));
    let w = haze_coord(address.xy,s);
    let first = min(s, 1.0);
    return light * mix(vec3f(1.0), textureSampleLevel(left_, level_, w, 0.0).rgb, first) + textureSampleLevel(added, level_, w, 0.0).rgb * first;
}

fn through_haze(light: vec3f, uv: vec2f, away: f32) -> vec3f {
    let mu = dot(normalize(ray_of(uv*vec2f(F.width,F.height))),-normalize(F.middle));
    return haze_at(light,haze_address(uv,mu),away);
}

fn sky_lookup(mu: f32, nu: f32) -> Glow {
    let horizon = horizon_cosine();
    let x = sqrt(saturate((mu-horizon)/(1.0-horizon)));
    let uv = inset(vec2f(x,nu*0.5+0.5),vec2f(textureDimensions(added).xy));
    let a = haze_coord(uv,f32(HAZE_SLICES+1u));
    let b = haze_coord(uv,f32(HAZE_SLICES+2u));
    let gas = textureSampleLevel(added,level_,a,0.0).rgb;
    let dust = textureSampleLevel(left_,level_,a,0.0).rgb;
    let broad = textureSampleLevel(added,level_,b,0.0).rgb;
    let trans = textureSampleLevel(left_,level_,b,0.0).rgb;
    return Glow(gas*gas_phase(nu)+dust*dust_phase(nu)+broad,trans);
}

fn open_sky(view: vec3f, at: vec2f) -> vec3f {
    if ((F.flags & MAGENTA_SKY) != 0u) { return vec3f(2.0, 0.0, 2.0); }
    let up = normalize(-F.middle);
    let mu = dot(view, up);
    let nu = dot(view, F.sun);
    var r = NO_GLOW;
    var clear = to_sea(F.high,mu)<0.0;
    if (F.planet!=0u && F.high>AIR) {
        // Enter at the outer atmosphere. All remaining terms are local
        // to the planet even when the eye is many radii away.
        let impact = camera_line(at,ray_of(at)).xyz*0.001;
        let q = SEA*SEA-dot(impact,impact);
        let span = q+AIR*(2.0*SEA+AIR);
        clear = mu>=0.0 || q<0.0;
        if (mu<0.0 && span>0.0) {
            let v = sqrt(span);
            let sun = (dot(impact,F.sun)-v*nu)/(SEA+AIR);
            let stop = select(v-sqrt(max(0.0,q)),2.0*v,clear);
            r = air_along(AIR,-v/(SEA+AIR),sun,nu,0.0,stop,20u,r,0);
        }
    } else if (angular_sky() && mu>=horizon_cosine()) { r = sky_lookup(mu,nu); }
    else {
        let air = in_air(F.high,mu);
        if (air.y>air.x) { r = air_along(F.high,mu,dot(F.sun,up),nu,air.x,air.y,20u,r,select(0,1,air.x==0.0)); }
    }
    // The sun's disc, a little darker towards its edge.
    let off = length(view - F.sun) / SUN_WIDTH;
    if (clear) {
        if (off < 1.0) { r.light += r.left * SUN_POWER * 14.0 * (0.4 + 0.6 * sqrt(1.0 - off * off)); }
        // And the glare it makes in any eye.
        r.light += r.left * SUN_POWER * (0.5 * exp(-0.45 * max(off - 1.0, 0.0)) + 0.03 * exp(-0.06 * off));
    }
    return r.light + NIGHT * r.left;
}

// A fixed ray has one impact parameter and one angular address at
// every event. Only the prefix depth and the side of the limb change.
struct AirAddress {
    uv: vec2f,
    floor_: f32,
    q: f32,
    eye: f32,
    phase: vec2f,
}

fn air_coordinates(eye: f32, q: f32, nu: f32, eye_sun: f32, projected: f32) -> AirAddress {
    let size = textureDimensions(added);
    let count = size.x-2u*LIMB_COLUMNS;
    let floor_ = max(0.0,-q/(sqrt(max(0.0,SEA*SEA-q))+SEA));
    let v0 = sqrt(max(0.0,q));
    let x = select(sqrt(saturate(v0/SEA))*f32(count-1u),
                   f32(count)+sqrt(saturate(floor_/AIR_FLOOR))*f32(LIMB_COLUMNS-1u),q<0.0);
    let distance = max(1.0,eye-v0);
    let angular = solar_range(distance,eye_sun);
    let at = asinh((projected-v0*nu)*(12.0/SEA));
    let y = saturate((at-angular.x)/(angular.y-angular.x))*f32(size.y-1u);
    let uv = (vec2f(x,y)+0.5)/vec2f(size.xy);
    return AirAddress(uv,floor_,q,eye,vec2f(gas_phase(nu),dust_phase(nu)));
}

fn air_address(view: vec3f, line: vec4f, eye_sun: f32) -> AirAddress {
    let eye = line.w*0.001;
    let impact = line.xyz*0.001;
    let q = SEA*SEA-dot(impact,impact);
    return air_coordinates(eye,q,dot(view,F.sun),eye_sun,dot(impact,F.sun));
}

fn radial_prefix(address: AirAddress, height: f32, v: f32) -> Glow {
    // Very near the horizon q can round to zero from either side.
    // Any visible event beyond closest approach needs the outgoing
    // branch even if the rounded impact parameter would touch sea.
    let width = f32(textureDimensions(added).x);
    let back = f32(LIMB_COLUMNS)/width;
    let outgoing = v<0.0;
    let x = select(address.uv.x,max(address.uv.x+back,1.0-back+0.5/width),outgoing);
    let uv = vec2f(x,address.uv.y);
    // Close to tangency two rounded altitudes can coincide. The two
    // distances still resolve the separation along the ray directly.
    let r = SEA+address.floor_;
    let radial = v*v-select(max(0.0,address.q),0.0,outgoing);
    let rise = select(height,radial/(sqrt(max(0.0,r*r+radial))+r),address.q<65536.0);
    let z = sqrt(saturate(rise/AIR_FLOOR))*f32(AIR_ROWS-1u);
    let a = vec3f(uv,(z+0.5)/f32(2u*AIR_ROWS));
    let b = a+vec3f(0.0,0.0,0.5);
    let gas = textureSampleLevel(added,level_,a,0.0).rgb;
    let dust = textureSampleLevel(left_,level_,a,0.0).rgb;
    let broad = textureSampleLevel(added,level_,b,0.0).rgb;
    let trans = textureSampleLevel(left_,level_,b,0.0).rgb;
    return Glow(gas*address.phase.x+dust*address.phase.y+broad,trans);
}
