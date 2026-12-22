// WHY: what the air is made of: gas that scatters blue light most, dust close to the ground that scatters all
// colours forward, and ozone that swallows some. Everything the sky, the haze and a red evening sun look like
// follows from these few numbers. Lengths are kilometres here, heights are above the sea.

const SEA = 6371.0;             // from the middle of the world to the sea
const AIR = 100.0;              // above it there is none
const SUN_POWER = vec3f(3.75, 3.55, 3.25);
const PI = 3.14159265;

struct Medium { gas : vec3f, dust : f32, lost : vec3f }     // scattered by each, and lost altogether, for each kilometre
fn air_coefficients(molecules: f32, aerosol: f32, band: f32) -> Medium {
    let gas = vec3f(0.005802,0.013558,0.0331)*molecules;
    let dust = 0.003996*aerosol*F.haze;
    let ozone = vec3f(0.00065,0.001881,0.000085)*band;
    return Medium(gas,dust,gas+dust*1.11+ozone);
}
fn ozone_at(h: f32) -> f32 { return max(0.0,1.0-abs(h-25.0)/15.0); }

// Exact average on a linear height interval. Clip each side of the ozone
// triangle separately. Avoid cancellation on almost horizontal chords.
fn linear_air(h0: f32, h1: f32) -> Medium {
    let low = max(0.0,min(h0,h1));
    let high = max(0.0,max(h0,h1));
    let dh = high-low;
    let rate = vec2f(1.0/8.0,1.0/1.2);
    let x = dh*rate;
    let weight = select((1.0-exp(-x))/max(x,vec2f(1e-7)),1.0-x*(0.5-x/6.0),x<vec2f(0.01));
    // The tangent bound can dip below sea level. Integrate the clipped
    // constant part separately, rather than lifting the entire chord.
    let above = select(1.0,dh/max(1e-8,abs(h1-h0)),min(h0,h1)<0.0);
    let fraction = mix(vec2f(1.0),exp(-low*rate)*weight,above);
    var ozone = 0.0;
    if (high>10.0 && low<40.0) {
        let l = max(10.0,low);
        let r = min(40.0,high);
        let centre = clamp(25.0,l,r);
        let area = (centre-l)*(ozone_at(l)+ozone_at(centre))+(r-centre)*(ozone_at(centre)+ozone_at(r));
        ozone = select(0.5*area/max(dh,1e-6),ozone_at(low),dh<1e-5);
    }
    return air_coefficients(fraction.x,fraction.y,above*ozone);
}
fn gas_phase(nu: f32) -> f32 { return 3.0 / (16.0 * PI) * (1.0 + nu * nu); }
fn dust_phase(nu: f32) -> f32 {
    let g = 0.78;
    return 3.0 / (8.0 * PI) * (1.0 - g * g) * (1.0 + nu * nu) / ((2.0 + g * g) * pow(max(1.0 + g * g - 2.0 * g * nu, 1e-4), 1.5));
}

// Along a ray from height `high` whose direction has the cosine `mu` with straight up. Differences of squares of
// 6371 km are written out, or 32 bits would lose the metres.
fn height_after(high: f32, mu: f32, t: f32) -> f32 {
    let r = SEA + high;
    let more = t * t + 2.0 * r * t * mu + high * (2.0 * SEA + high);
    return more / (sqrt(max(more + SEA * SEA, 0.0)) + SEA);
}
fn to_sea(high: f32, mu: f32) -> f32 {         // -1: never
    let b = (SEA + high) * mu;
    let c = max(high, 0.0) * (2.0 * SEA + high);
    let d = b * b - c;
    if (mu >= 0.0 || d < 0.0) { return -1.0; }
    return c / (-b + sqrt(d));
}
// Where the ray is inside the air. x > y: nowhere.
fn in_air(high: f32, mu: f32) -> vec2f {
    let b = (SEA + high) * mu;
    let d = b * b + (AIR - high) * (2.0 * SEA + AIR + high);
    if (d < 0.0) { return vec2f(1.0, 0.0); }
    let root = sqrt(d);
    return vec2f(max(0.0, -b - root), -b + root);
}

// The table of what is left of a ray that comes in from space: by height, and by the cosine with straight up.
fn through_place(high: f32, mu: f32) -> vec2f {
    let h = clamp(high, 0.0, AIR);
    let all_ = sqrt(AIR * (2.0 * SEA + AIR));
    let rho = sqrt(h * (2.0 * SEA + h));
    let d = in_air(h, mu).y;
    let least = AIR - h;
    return vec2f((d - least) / (rho + all_ - least), rho / all_);
}
