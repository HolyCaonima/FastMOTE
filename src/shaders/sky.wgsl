// WHY: light in the air, looked up and added along a ray. Used for the sky, for the haze before far mountains, and for
// the tables. Whoever uses this file declares `through` (what is left of a ray from space), `many` (light scattered
// more than once) and `level_` (a linear sampler).

fn inset(x: vec2f, size: vec2f) -> vec2f { return (clamp(x, vec2f(0.0), vec2f(1.0)) * (size - 1.0) + 0.5) / size; }

// What is left of sunlight at a height, where the sun's cosine with straight up is `mu`. The world itself is in the
// way of a sun that has set, half of its disc at a time.
fn sun_through(high: f32, mu: f32) -> vec3f {
    let h = max(high, 0.0);
    let level = -sqrt(h * (2.0 * SEA + h)) / (SEA + h);
    let risen = smoothstep(-0.00465, 0.00465, mu - level);
    if (risen <= 0.0) { return vec3f(0.0); }
    let left = textureSampleLevel(through, level_, inset(through_place(h, max(mu, level + 1e-4)), vec2f(256.0, 64.0)), 0.0).rgb;
    return left * risen;
}
fn many_at(high: f32, mu: f32) -> vec3f {
    return textureSampleLevel(many, level_, inset(vec2f(mu * 0.5 + 0.5, sqrt(clamp(high / AIR, 0.0, 1.0))), vec2f(32.0)), 0.0).rgb;
}

struct Glow { light : vec3f, left : vec3f }
// Light that the air sends back along a piece of a ray, and what it leaves of the light behind. `mu`, `sun_mu`: cosines
// of the ray and the sun with straight up where the ray begins; `nu`: of the two with each other. `close`: where the
// steps are short, since the air is thickest there: 1 at the eye, -1 at the far end, 0 nowhere.
fn air_along(high: f32, mu: f32, sun_mu: f32, nu: f32, from_: f32, to: f32, steps: u32, before: Glow, close: i32) -> Glow {
    var r = before;
    let gas = gas_phase(nu);
    let dust = dust_phase(nu);
    var last = from_;
    var height = height_after(high,mu,last);
    for (var i = 0u; i < steps; i++) {
        let s = f32(i + 1u) / f32(steps);
        let next = mix(from_, to, select(select(s, s * s, close > 0), 1.0 - (1.0 - s) * (1.0 - s), close < 0));
        let t = 0.5 * (last + next);
        let h = height_after(high, mu, t);
        let far_h = height_after(high,mu,next);
        // Match the Simpson mean height while retaining an analytic
        // exponential profile. Source samples need not set the gas depth.
        let bend = max(0.0,(height+far_h-2.0*h)/3.0);
        let m = linear_air(height-bend,far_h-bend);
        height = far_h;
        let sun_here = ((SEA + high) * sun_mu + t * nu) / (SEA + h);
        let lit_ = sun_through(h, sun_here) * (m.gas * gas + m.dust * dust) + many_at(h, sun_here) * (m.gas + m.dust);
        let left = exp(-m.lost * (next - last));
        r.light += r.left * SUN_POWER * lit_ * (1.0 - left) / max(m.lost, vec3f(1e-7));
        r.left *= left;
        last = next;
    }
    return r;
}
const NO_GLOW = Glow(vec3f(0.0), vec3f(1.0));
const NIGHT = vec3f(0.0013, 0.0019, 0.0034);        // it is never quite dark

// In the local volume the last two planes are indexed by
// sky angle. Keep the distance prefix exactly on the first 32 planes.
const HAZE_SLICES = 32u;
// At nadir most of the horizontal range is underground. Compress
// those columns in inverse distance, leaving a 2 km margin below sea.
// At the tangent the weight and its first derivative both vanish.
fn haze_curve(mu: f32) -> vec2f {
    let far = 1.0/(F.haze_far-F.haze_near);
    if (F.planet==0u || F.high>40.0) { return vec2f(far,0.0); }
    let h = max(0.0,F.high)+2.0;
    let tangent = sqrt(h*(2.0*(SEA-2.0)+h))/(SEA-2.0+h);
    let down = saturate((-mu-tangent)/(1.0-tangent));
    // As the eye rises, concentrate knots at the dense end of
    // the path using a fractional linear map of sqrt(distance).
    let focus = 1.5*down*smoothstep(3.0,28.0,F.high);
    return vec2f(mix(far,1.0/h,down*down),focus);
}

fn haze_coord(uv: vec2f, s: f32) -> vec3f {
    return vec3f(uv,(max(s,1.0)-0.5)/f32(HAZE_SLICES+2u));
}
fn angular_sky() -> bool { return F.planet!=0u && F.high>=0.0 && F.high<=40.0; }
fn horizon_cosine() -> f32 {
    return -sqrt(max(F.high,0.0)*(2.0*SEA+F.high))/(SEA+F.high);
}

// Roughly centre each screen column on the limb. The centre need not
// be exact. The two maps must agree so that the ray itself stays put.
fn haze_screen(uv: vec2f, inverse: bool) -> vec2f {
    if (!angular_sky()) { return uv; }
    let up = -normalize(F.middle);
    let tilt = dot(up,F.up);
    let axis = axis_of(F);
    let dx = (uv.x*f32(F.width)-axis.x)/F.focal;
    let slope = dot(up,F.ahead+dx*F.right)-horizon_cosine()*sqrt(1.0+dx*dx);
    let y = (axis.y+F.focal*slope/max(0.2,tilt))/f32(F.height);
    let centre = clamp(y,0.05,0.95);
    let gain = 1.5*smoothstep(0.25,0.75,tilt)*(1.0-smoothstep(0.35,0.55,abs(y-0.5)));
    let d = uv.y-centre;
    let r = saturate(abs(d)/select(centre,1.0-centre,d>0.0));
    let scale = select((1.0+gain)/(1.0+gain*r),1.0/(1.0+gain*(1.0-r)),inverse);
    return vec2f(uv.x,centre+scale*d);
}

// Above the local weather, every visible surface or cloud event lies
// in the lowest 15 km. Address air by impact parameter and altitude.
// The same 34 planes hold two phase-free records per height.
const AIR_FLOOR = 15.0;
const AIR_ROWS = 17u;
const LIMB_COLUMNS = 20u;

fn radial_air() -> bool {
    return F.planet!=0u && F.high>40.0 && F.high*1000.0>=F.land_limit+28672.0 &&
           max(F.cloud_base+F.cloud_depth,F.fog_top)+EARTH_CEILING<=AIR_FLOOR*1000.0;
}

// The solar cosine at the shell floor is affine in view.sun. Concentrate
// the angular samples across sunrise, including on the far limb.
fn solar_range(distance: f32, eye_sun: f32) -> vec2f {
    // At closest approach the projected solar coordinate cannot exceed
    // the radius of the support. Keep the angular resolution in deep space.
    let range_ = (SEA+F.high)*eye_sun+vec2f(-distance,distance);
    return asinh(clamp(range_,vec2f(-SEA-AIR_FLOOR),vec2f(SEA+AIR_FLOOR))*(12.0/SEA));
}
