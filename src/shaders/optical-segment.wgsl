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
