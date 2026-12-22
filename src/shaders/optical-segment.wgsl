// Shared formal solution. Keep small absorption and the first moment
// accurate where subtracting almost equal exponentials loses the layer.
fn opacity_mass(tau: f32) -> f32 {
    if (tau < 0.01) { return tau*(1.0-tau*(0.5-tau/6.0)); }
    return 1.0-exp(-tau);
}

// Mean fractional optical depth of a collision in the interval. For an
// affine source the source evaluated here is the exact weighted mean.
fn optical_centre(tau: f32) -> f32 {
    if (tau < 0.25) { return 0.5-tau*(1.0/12.0-tau*tau/720.0); }
    let t = exp(-tau);
    return 1.0/tau-t/(1.0-t);
}

// In-order composition. One source per optical interval, with any number
// of overlapping materials already summed into its depth.
fn add_segment(prefix: vec4f, tau: f32, source: vec3f) -> vec4f {
    let w = prefix.w*opacity_mass(tau);
    return vec4f(prefix.xyz+w*source,prefix.w-w);
}

// Spectral formal solution. Depth is additive even when scattering is
// disabled or an opaque channel has already underflowed to zero.
struct OpticalResponse {
    light: vec3f,
    depth: vec3f,
}
fn optical_weight(tau: vec3f) -> vec3f {
    return select(1.0-exp(-tau),tau*(1.0-tau*(0.5-tau/6.0)),tau<vec3f(0.01));
}
fn compose_optics(a: OpticalResponse, b: OpticalResponse) -> OpticalResponse {
    return OpticalResponse(a.light+exp(-a.depth)*b.light,a.depth+b.depth);
}

// Error in T at exit, error in T before a change of source and the
// residual of the directional source. Values refer to this interval.
fn transport_error(tau: f32, thickest: f32, end: f32, prefix: f32, variation: f32,
                   residual: f32, background: f32) -> vec2f {
    let transmission = exp(-max(0.0,tau-end))*opacity_mass(end);
    let radiance = transmission*background+opacity_mass(prefix)*variation+
                   opacity_mass(thickest+end)*residual;
    return vec2f(transmission,radiance);
}
