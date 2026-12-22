// Integrate a compact C1 bank along a chord with linear height. The
// rising and falling ramps do not overlap. Write them as a difference
// of steps so a single query can span the entire bank or graze either lip.
const CLOUD_SHAPE = vec4f(0.0,0.13,0.58,1.0);
const MIST_SHAPE = vec4f(0.0,0.20,0.34,0.92);

// Average of 3x^2 - 2x^3 on a clipped interval. Its odd terms about
// the midpoint integrate to zero. Count the saturated tail separately.
// Working in fractions of the input chord avoids subtracting two nearly
// equal quartic primitives on a nearly horizontal ray.
fn bank_mean(h: f32, width: f32, shape: vec4f) -> f32 {
    if (width < 0.00001) {
        return smoothstep(shape.x,shape.y,h)*(1.0-smoothstep(shape.z,shape.w,h));
    }
    let scale = 1.0/(shape.yw-shape.xz);
    let right = saturate(vec2f(0.5)+(h-shape.yw)/width);
    let left = saturate(vec2f(0.5)+(shape.xz-h)/width);
    let weight = max(vec2f(0.0),1.0-right-left);
    let m = saturate((h-shape.xz+0.5*width*(left-right))*scale);
    let w = width*weight*scale;
    let ramp = m*m*(3.0-2.0*m)+w*w*(0.25-0.5*m);
    let area = right+weight*ramp;
    return saturate(area.x-area.y);
}

// On a rising edge the condensed fraction is r(t)=3t²-2t³. The same
// fraction also sets the erosion threshold. Integrate their product on
// each ramp separately. Four Gauss points see the scalar polynomial only,
// with no weather or light lookups. The flat middle has an exact integral.
fn gated_ramp(lo: f32, hi: f32, edge: f32, roots: vec2f) -> f32 {
    let clip = clamp(roots,vec2f(lo),vec2f(hi));
    let span = hi-clip.y;
    let mid = 0.5*(hi+clip.y);
    let full = span*(mid*mid*(3.0-2.0*mid)+span*span*(0.25-0.5*mid));
    let w = clip.y-clip.x;
    let t = clip.x+w*vec4f(0.069431844,0.330009478,0.669990522,0.930568156);
    let r = t*t*(3.0-2.0*t);
    let gate = smoothstep(vec4f(-0.045),vec4f(0.23),edge+0.42*(r-1.0));
    return full+w*dot(r*gate,vec4f(0.173927423,0.326072577,0.326072577,0.173927423));
}

fn gated_cloud(h: f32, width: f32, mean: f32, edge: f32) -> f32 {
    let a = h-0.5*width;
    let b = h+0.5*width;
    let roof = CLOUD_SHAPE.z;
    let base = CLOUD_SHAPE.y;
    if (width<0.001 || (a>=base && b<=roof)) {
        return mean*smoothstep(-0.045,0.23,edge+0.42*(mean-1.0));
    }
    let body = max(0.0,min(b,roof)-max(a,base))*smoothstep(-0.045,0.23,edge);
    // Invert smoothstep once for both ramps. On the clipped interval
    // the gate is a polynomial with no remaining breaks.
    let cut = saturate(1.0+(vec2f(-0.045,0.23)-edge)/0.42);
    let roots = 0.5+sin(asin(2.0*cut-1.0)/3.0);
    let lower = gated_ramp(saturate(a/base),saturate(b/base),edge,roots);
    let upper = gated_ramp(saturate((1.0-b)/(1.0-roof)),saturate((1.0-a)/(1.0-roof)),edge,roots);
    return (body+base*lower+(1.0-roof)*upper)/width;
}
