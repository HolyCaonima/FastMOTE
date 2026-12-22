// On one ray v is distance along the incoming line from closest
// approach. For q=R^2-impact^2, v^2=q+h(2R+h). Work in v so even
// a tangent crossing has a finite Jacobian. Heights and v are in km.
struct AirPrefix {
    gas: vec3f,
    dust: vec3f,
    broad: vec3f,
    trans: vec3f,
}

fn air_piece(prefix: AirPrefix, a: f32, b: f32, v: f32, w: f32, sun: f32, nu: f32) -> AirPrefix {
    let ds = max(0.0,v-w);
    let mean = 0.5*(a+b);
    // The midpoint lies below the secant by the sag of the transverse
    // displacement. Use its Simpson mean correction for the density.
    let sag = max(0.0,ds*ds-(a-b)*(a-b))/(8.0*(SEA+mean));
    let h = mean-sag;
    let m = linear_air(a-2.0*sag/3.0,b-2.0*sag/3.0);
    let mu = (sun-0.5*(v+w)*nu)/(SEA+h);
    let trans = exp(-m.lost*ds);
    let weight = prefix.trans*SUN_POWER*(1.0-trans)/max(m.lost,vec3f(1e-7));
    let beam = weight*sun_through(h,mu);
    return AirPrefix(prefix.gas+beam*m.gas,prefix.dust+beam*m.dust,
                     prefix.broad+weight*many_at(h,mu)*(m.gas+m.dust),prefix.trans*trans);
}

fn radial_column(id: vec2u, size: vec2u, eye_sun: f32) {
    // The first columns land at sea. The others miss it. Each pair
    // shares the incoming path and stores one side of the tangent.
    let count = size.x-2u*LIMB_COLUMNS;
    if (id.x>=count+LIMB_COLUMNS) { return; }
    let limb = id.x>=count;
    let u = f32(id.x)/f32(count-1u);
    let x = f32(i32(id.x)-i32(count))/f32(LIMB_COLUMNS-1u);
    let floor_ = select(0.0,AIR_FLOOR*x*x,limb);
    let v0 = select(SEA*u*u,0.0,limb);
    let q = v0*v0-floor_*(2.0*SEA+floor_);
    let eye = sqrt(q+F.high*(2.0*SEA+F.high));
    let angular = solar_range(eye-v0,eye_sun);
    let at = mix(angular.x,angular.y,f32(id.y)/f32(size.y-1u));
    let projected = sinh(at)*(SEA/12.0);
    let nu = clamp((projected-(SEA+F.high)*eye_sun)/(eye-v0),-1.0,1.0);
    let sun = projected+v0*nu;
    var response = AirPrefix(vec3f(0.0),vec3f(0.0),vec3f(0.0),vec3f(1.0));
    let outer = min(AIR,F.high);
    var last = outer;
    var v = sqrt(q+outer*(2.0*SEA+outer));
    // Integrate the upper atmosphere just once. Then march the height
    // knots down and, for a limb ray only, up the far side.
    let lower = i32(AIR_ROWS)-1;
    let end = select(0,-lower,limb);
    for (var i=lower+12; i>=end; i--) {
        let f = f32(i)/f32(lower);
        var h = floor_+AIR_FLOOR*f*f;
        if (i>lower) {
            let t = f32(i-lower)/13.0;
            h = mix(floor_+AIR_FLOOR,outer,t*t);
        }
        let w = select(1.0,-1.0,i<0)*sqrt(max(0.0,q+h*(2.0*SEA+h)));
        response = air_piece(response,last,h,v,w,sun,nu);
        last = h;
        v = w;
        if (i>lower) { continue; }
        // Both sides own the common tangent sample.
        for (var j=0u; j<select(1u,2u,limb && i==0); j++) {
            let x_ = id.x+select(0u,LIMB_COLUMNS,i<0 || j==1u);
            let p = vec3u(x_,id.y,u32(abs(i)));
            let b = p+vec3u(0,0,AIR_ROWS);
            textureStore(added,p,vec4f(response.gas,0.0));
            textureStore(left,p,vec4f(response.dust,0.0));
            textureStore(added,b,vec4f(response.broad,0.0));
            textureStore(left,b,vec4f(response.trans,0.0));
        }
    }
}
