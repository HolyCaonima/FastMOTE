// Small double-precision models for the optical field design. These are
// CPU oracles for segments and bounds. They do not time a rendering path.
const exp = Math.exp;
export const absorbed = u => -Math.expm1(-u);
export const identity = () => ({ C: 0, T: 1 });

export function compose(near, far) {
    return { C: near.C + near.T * far.C, T: near.T * far.T };
}

// Moments of exp(-u) (u/U)^k du. Series terms keep their scale at U -> 0.
export function moment(U, k) {
    if (!(U >= 0) || !Number.isInteger(k) || k < 0 || k > 2) throw Error('Invalid moment');
    if (k === 0) return absorbed(U);
    if (U < 0.5) {
        let term = U, sum = 0;
        for (let j = 0; j < 20; j++) {
            sum += term / (k + j + 1);
            term *= -U / (j + 1);
        }
        return sum;
    }
    return k * moment(U, k - 1) / U - exp(-U);
}

export function opticalSegment(U, a, b = 0, c = 0) {
    return { C: a * absorbed(U) + b * moment(U, 1) + c * moment(U, 2), T: exp(-U) };
}

// Exact homogeneous mixture. q is radiance per metre, so emitting vacuum
// needs no division by extinction. Overlap is resolved before integration.
export function homogeneous(metres, components) {
    let sigma=0, q=0;
    for(const part of components) {
        sigma+=part.sigma;
        q+=part.q;
    }
    const U=metres*sigma;
    return {C:metres*q*(U ? absorbed(U)/U : 1), T:exp(-U)};
}

// Q1 corners in x-fastest order. The chord is clipped in local coordinates
// but length is measured along the physical ray, in metres.
export function q1(corners, [x,y,z]) {
    const x0 = 1 - x, y0 = 1 - y;
    const plane = i => (corners[i] * x0 + corners[i+1] * x) * y0
                     + (corners[i+2] * x0 + corners[i+3] * x) * y;
    return plane(0) * (1-z) + plane(4) * z;
}
export function q1Tau(corners, a, b, metres) {
    const at = f => q1(corners, a.map((v,i) => v + f * (b[i] - v)));
    const d = 0.5 / Math.sqrt(3);
    return 0.5 * metres * (at(0.5 - d) + at(0.5 + d));
}
export function restrict(corners, octant) {
    return Array.from({length:8}, (_,i) => q1(corners,
        [0,1,2].map(k => (((octant>>k)&1) + ((i>>k)&1)) / 2)));
}

// Integral of peak * max(0,1 - (x-c)^T A (x-c))^2. The caller supplies
// the origin and unit ray transformed to the ellipsoid's unit sphere.
export function kernelTau(origin, dir, a, b, peak) {
    const dot = (v,w) => v[0]*w[0] + v[1]*w[1] + v[2]*w[2];
    const A = dot(dir,dir);
    const centre = -dot(origin,dir)/A;
    const perp = origin.map((v,i) => v + dir[i]*centre);
    const h = 1 - dot(perp,perp);
    if (h <= 0) return 0;
    const r = Math.sqrt(h/A);
    const l = Math.max(-1,(a-centre)/r), u = Math.min(1,(b-centre)/r);
    if (l >= u) return 0;
    // Integrate the quartic after recentring on the clipped chord.
    const m = 0.5*(l+u), d = 0.5*(u-l);
    const v = (1-m)*(1+m);
    return peak*h*h*r*(2*d)*(v*v + (4*m*m-2*v)*d*d/3 + d**4/5);
}

// Exact altitude from a surface-relative starting height. Use the two
// expanded products to preserve the small height along grazing segments.
export function altitude(R, h0, mu, t) {
    const diff = h0*(2*R+h0) + t*(2*(R+h0)*mu + t);
    return diff / (Math.sqrt(R*R + diff) + R);
}

function expLinear(h0, h1, H, metres) {
    const delta = Math.abs(h0-h1)/H;
    return metres * exp(-Math.min(h0,h1)/H) * (delta ? absorbed(delta)/delta : 1);
}

// On a smooth shell the secant of height is above it, the tangent below.
// No Chapman lookup is needed for this slow, independently testable bound.
export function shellBounds(R, h0, mu, H, rate, a, b, budget, depth = 0) {
    const height = t => altitude(R,h0,mu,t);
    const mid = (a+b)/2, hm = height(mid);
    const slope = (mid+(R+h0)*mu)/(R+hm);
    const dh = 0.5*(b-a)*slope;
    const lo = rate*expLinear(height(a),height(b),H,b-a);
    const hi = rate*expLinear(hm-dh,hm+dh,H,b-a);
    if (hi-lo <= budget) return {lo,hi,segments:1};
    if (depth === 30) throw Error('Unresolved shell interval');
    const left = shellBounds(R,h0,mu,H,rate,a,mid,budget/2,depth+1);
    const right = shellBounds(R,h0,mu,H,rate,mid,b,budget/2,depth+1);
    return {lo:left.lo+right.lo,hi:left.hi+right.hi,segments:left.segments+right.segments};
}

// A deliberately one-dimensional hierarchy. Each fine cell stores optical
// thickness and a source linear in position. The line mean is available
// here only because the chord is fixed. It is NOT a 3D average-density rule.
export function chordTree(cells) {
    function build(i,j) {
        const a = cells[i].left, b = cells[j-1].right;
        let U = 0;
        for (let k=i;k<j;k++) U += cells[k].tau;
        let prefix = 0, D = 0, eta = 0;
        const P = k => a+(b-a)*((k-i)/(j-i));
        for (let k=i;k<j;k++) {
            const cell = cells[k];
            prefix += cell.tau;
            D = Math.max(D,Math.abs(prefix-U*((k+1-i)/(j-i))));
            eta = Math.max(eta, Math.abs(cell.left-P(k)), Math.abs(cell.right-P(k+1)));
        }
        const node = {U,a,b,D,eta};
        if (j-i>1) {
            const mid = Math.floor((i+j)/2);
            node.children = [build(i,mid),build(mid,j)];
        }
        return node;
    }
    return build(0,cells.length);
}

export function traverse(root, eps, shadow = false) {
    let visits = 0, accepted = 0, error = 0;
    let out = identity();
    function visit(node) {
        visits++;
        const {U,a,b,D,eta,children} = node;
        const mass = absorbed(U);
        const bound = shadow ? 0 : eta*mass + absorbed(D)*Math.abs(b-a);
        if (children && bound > eps*mass) {
            visit(children[0]);
            visit(children[1]);
            return;
        }
        accepted++;
        error += out.T*bound;
        out = compose(out,shadow ? {C:0,T:exp(-U)} : opticalSegment(U,a,b-a));
    }
    visit(root);
    return {...out,visits,accepted,error};
}

// Compile one axial certificate directly from a continuous, rectilinear
// Q1 residual grid. Vertices are in x-fastest order. All extrema are
// Bernstein hulls in real arithmetic. GPU storage needs outward rounding.
export function axialEnvelope(values, cells, extent, axis) {
    const u = (axis+1)%3, v = (axis+2)%3;
    const step = extent.map((s,i)=>s/cells[i]);
    const stride = [1,cells[0]+1,(cells[0]+1)*(cells[1]+1)];
    const width = cells[u]+1, height = cells[v]+1;
    const F = new Float64Array(width*height);
    const middle = new Float64Array(F.length);
    const gradient = [0,0,0];
    let lo=0, hi=0, epsilon=0, opposite=0;
    function measure(plane) {
        for (let y=0;y<height;y++) for (let x=0;x<width;x++) {
            const i = x+width*y, p = plane[i];
            lo = Math.min(lo,p);
            hi = Math.max(hi,p);
            if (x) gradient[u] = Math.max(gradient[u],Math.abs(p-plane[i-1])/step[u]);
            if (y) gradient[v] = Math.max(gradient[v],Math.abs(p-plane[i-width])/step[v]);
        }
    }
    for (let z=0;z<cells[axis];z++) {
        for (let y=0;y<height;y++) for (let x=0;x<width;x++) {
            const i = x+width*y;
            const k = x*stride[u]+y*stride[v]+z*stride[axis];
            const a = values[k], b = values[k+stride[axis]];
            epsilon = Math.max(epsilon,Math.abs(a),Math.abs(b));
            // F, middle, next F are the three quadratic controls.
            middle[i] = F[i]+0.5*step[axis]*a;
            F[i] = middle[i]+0.5*step[axis]*b;
        }
        measure(middle);
        measure(F);
    }
    for (const p of F) opposite = Math.max(opposite,Math.abs(p));
    return {axis,epsilon,variation:hi-lo,gradient,opposite};
}

// a and b lie in [0,extent]. A clipped interval may not span both faces.
export function depthBounds(a,b,extent,env) {
    const delta = b.map((x,i)=>Math.abs(x-a[i]));
    const L = Math.hypot(...delta);
    const {axis,epsilon,variation,gradient,opposite} = env;
    const naive = L*epsilon;
    if (!delta[axis]) return {L,naive,pre:naive,end:naive};
    const side = delta.reduce((s,x,i)=>s+x*gradient[i],0);
    const scale = L/delta[axis];
    const pre = Math.min(naive,scale*(variation+side));
    const both = (a[axis]===0 && b[axis]===extent[axis]) ||
                 (b[axis]===0 && a[axis]===extent[axis]);
    return {L,naive,pre,end:both ? Math.min(pre,scale*(opposite+side)) : pre};
}
