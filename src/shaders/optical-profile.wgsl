// Integrate a compact C1 bank along a chord with linear height. The
// rising and falling ramps do not overlap. Write them as a difference
// of steps so a single query can span the entire bank or graze either lip.
const CLOUD_SHAPE = vec4f(0.0,0.10,0.80,1.0);
const CLOUD_RIM = 0.18;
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
// each ramp separately. Inside the two cuts r * smoothstep(a + b*r)
// has degree twelve. Seven Gauss points integrate it exactly without
// any extra weather or light lookups.
fn gated_ramp(lo: f32, hi: f32, edge: f32, roots: vec2f) -> f32 {
    let clip = clamp(roots,vec2f(lo),vec2f(hi));
    let span = hi-clip.y;
    let mid = 0.5*(hi+clip.y);
    let full = span*(mid*mid*(3.0-2.0*mid)+span*span*(0.25-0.5*mid));
    let w = clip.y-clip.x;
    let t = clip.x+w*vec4f(0.025446044,0.129234407,0.297077424,0.5);
    let u = clip.y-w*vec3f(0.025446044,0.129234407,0.297077424);
    let r = t*t*(3.0-2.0*t);
    let s = u*u*(3.0-2.0*u);
    let left = r*smoothstep(vec4f(-0.045),vec4f(0.23),edge+CLOUD_RIM*(r-1.0));
    let right = s*smoothstep(vec3f(-0.045),vec3f(0.23),edge+CLOUD_RIM*(s-1.0));
    return full+w*dot(left+vec4f(right,0.0),vec4f(0.064742483,0.139852696,0.190915025,0.208979592));
}

fn gated_cloud(h: f32, width: f32, mean: f32, edge: f32) -> f32 {
    let a = h-0.5*width;
    let b = h+0.5*width;
    let roof = CLOUD_SHAPE.z;
    let base = CLOUD_SHAPE.y;
    if (width<0.001 || (a>=base && b<=roof)) {
        return mean*smoothstep(-0.045,0.23,edge+CLOUD_RIM*(mean-1.0));
    }
    let body = max(0.0,min(b,roof)-max(a,base))*smoothstep(-0.045,0.23,edge);
    // Invert smoothstep once for both ramps. On the clipped interval
    // the gate is a polynomial with no remaining breaks.
    let cut = saturate(1.0+(vec2f(-0.045,0.23)-edge)/CLOUD_RIM);
    let roots = 0.5+sin(asin(2.0*cut-1.0)/3.0);
    let lower = gated_ramp(saturate(a/base),saturate(b/base),edge,roots);
    let upper = gated_ramp(saturate((1.0-b)/(1.0-roof)),saturate((1.0-a)/(1.0-roof)),edge,roots);
    return (body+base*lower+(1.0-roof)*upper)/width;
}
