//! uses air sky light optical-air
// Air between the eye and the ground. Store 32 distance steps and two
// sky planes nearby. Above the local weather, use the same storage for
// height prefixes along rays that can reach the surface or the limb.

@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var through : texture_2d<f32>;
@group(0) @binding(2) var many : texture_2d<f32>;
@group(0) @binding(3) var level_ : sampler;
@group(0) @binding(4) var added : texture_storage_3d<rgba16float, write>;
@group(0) @binding(5) var left : texture_storage_3d<rgba16float, write>;

// At fixed eye height and sun elevation, two cosines determine the
// whole path. Store the integrals before the phase functions so the sun
// and the forward lobe keep their angular resolution. The tangent has
// its own row and quadratic spacing on the visible side.
fn sky_column(id: vec2u, size: vec2u, sun_mu: f32) {
    let u = vec2f(id)/vec2f(size-1u);
    let mu = mix(horizon_cosine(),1.0,u.x*u.x);
    let nu = 2.0*u.y-1.0;
    let end = in_air(F.high,mu).y;
    var trans = vec3f(1.0);
    var gas = vec3f(0.0);
    var dust = vec3f(0.0);
    var broad = vec3f(0.0);
    var start = 0.0;
    var height = F.high;
    for (var i=1u; i<=20u; i++) {
        let f = f32(i)/20.0;
        let stop = end*(f*f);
        let t = 0.5*(start+stop);
        let h = height_after(F.high,mu,t);
        let next = height_after(F.high,mu,stop);
        let bend = max(0.0,(height+next-2.0*h)/3.0);
        let m = linear_air(height-bend,next-bend);
        let sun = ((SEA+F.high)*sun_mu+t*nu)/(SEA+h);
        let step = exp(-m.lost*(stop-start));
        let weight = trans * SUN_POWER * (1.0-step) / max(m.lost,vec3f(1e-7));
        let beam = weight * sun_through(h,sun);
        gas += beam*m.gas;
        dust += beam*m.dust;
        broad += weight*many_at(h,sun)*(m.gas+m.dust);
        trans *= step;
        height = next;
        start = stop;
    }
    textureStore(added,vec3u(id,HAZE_SLICES),vec4f(gas,0.0));
    textureStore(left,vec3u(id,HAZE_SLICES),vec4f(dust,0.0));
    textureStore(added,vec3u(id,HAZE_SLICES+1u),vec4f(broad,0.0));
    textureStore(left,vec3u(id,HAZE_SLICES+1u),vec4f(trans,0.0));
}

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(added);
    if (any(id.xy>=size.xy)) { return; }
    var uv = (vec2f(id.xy)+0.5)/vec2f(size.xy);
    if (angular_sky()) { uv = haze_screen(vec2f(id.xy)/vec2f(size.xy-1u),true); }
    let ray = normalize(ray_of(uv*vec2f(F.width,F.height)));
    let up = normalize(-F.middle);
    let mu = dot(ray, up);
    let sun_mu = dot(F.sun, up);
    if (radial_air()) { radial_column(id.xy,size.xy,sun_mu); return; }
    if (angular_sky()) { sky_column(id.xy,size.xy,sun_mu); }
    let nu = dot(ray, F.sun);
    let air = in_air(F.high, mu);
    // Behind the edge of the world the ray goes on as if there were none: mountains may stand there.
    var r = NO_GLOW;
    var last = F.haze_near;
    let curve = haze_curve(mu);
    for (var k = 0u; k < HAZE_SLICES; k++) {
        let s = f32(k + 1u) / f32(HAZE_SLICES);
        let x = s*(1.0+curve.y)/(1.0+s*curve.y);
        let next = F.haze_near+x*x/curve.x;
        let a = max(last, air.x);
        let b = min(next, air.y);
        if (b > a) { r = air_along(F.high, mu, sun_mu, nu, a, b, 3u, r, 0); }
        textureStore(added, vec3u(id.xy, k), vec4f(r.light, 1.0));
        textureStore(left, vec3u(id.xy, k), vec4f(r.left, 1.0));
        last = next;
    }
}
