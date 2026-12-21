//! uses field
// Persistent, planet-fixed state on the six faces of a single cube. The
// backtrace is in 3-space. A wind crossing a face samples its neighbour.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var linear_ : sampler;
@group(0) @binding(3) var old : texture_cube<f32>;
@group(0) @binding(4) var cells : texture_storage_2d_array<rgba16float, write>;

fn sphere(p: vec2f, face: u32) -> vec3f {
    switch face {
        case 0u: { return vec3f(1.0, -p.y, -p.x); }
        case 1u: { return vec3f(-1.0, -p.y, p.x); }
        case 2u: { return vec3f(p.x, 1.0, p.y); }
        case 3u: { return vec3f(p.x, -1.0, -p.y); }
        case 4u: { return vec3f(p.x, -p.y, 1.0); }
        default: { return vec3f(-p.x, -p.y, -1.0); }
    }
}
// Parametric low pressure systems seed curved bands of moisture. The
// tangential velocity turns parcels, with a smaller inward component.
fn circulation(n: vec3f, centre: vec3f, radius: f32, noise: f32) -> vec4f {
    let distance = length(n-centre) / radius;
    if (distance >= 1.0) { return vec4f(0.0); }
    let east = normalize(cross(centre, vec3f(0.0,1.0,0.0)));
    let pole = sign(centre.y);
    let azimuth = atan2(dot(n,cross(centre,east)),dot(n,east)+1e-7);
    let turn = pole*azimuth + 3.7*log(0.095+distance) - 0.006*F.weather_time;
    let bands = cos(2.0*turn + noise*1.85) + 0.36*sin(3.0*turn + distance*11.0);
    let edge = 1.0 - smoothstep(0.48,1.0,distance);
    let ring = smoothstep(0.036,0.105,distance);
    let moisture = edge * mix(-0.61, 0.25*bands + 0.35*(1.0-distance), ring);
    let around = cross(centre,n) / max(0.0001,distance*radius);
    let flow = (pole * around * 48.0 + cross(n,around)*9.0) * edge * ring;
    return vec4f(flow, moisture);
}

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let uv = (vec2f(id.xy) + 0.5) / vec2f(textureDimensions(cells));
    let n = normalize(sphere(uv * 2.0 - 1.0, id.z));
    let dist = vec3f(n * (RADIUS / STEP));
    let spot = Spot(vec3i(dist), vec3f(0.0));
    let mountain = relief_at(spot);
    let arid = arid_at(spot);
    let elevation = lift(mountain);
    // Broad sheared weather fronts. Rotate the tangent displacement around
    // each circulation centre without a latitude seam or a polar singularity.
    let warp = textureSampleLevel(grain, linear_, n * 0.56, 0.0);
    let v = normalize(n + cross(n,warp.gar - 0.5) * 0.12);
    let lat = v.y;
    let angle = 0.21*sin(lat*14.0 + warp.r*2.0);
    let c = cos(angle);
    let s = sin(angle);
    let swirled = vec3f(c*v.x - s*v.z, lat, s*v.x + c*v.z);
    let a = textureSampleLevel(grain, linear_, swirled * 0.89 + 0.1, 0.0);
    let b = textureSampleLevel(grain, linear_, n * 3.15 + a.gbr * 0.16, 0.0);
    // Jet bands, the prevailing wind and a tangential perturbation.
    let jet = cross(vec3f(0.0, 1.0, 0.0), n) * (26.0 * sin(n.y * 11.0 + a.r * 1.9));
    let low = circulation(n, normalize(vec3f(-0.31,0.48,-0.83)), 0.34, b.r-0.5)
            + circulation(n, normalize(vec3f(0.74,0.43,-0.58)), 0.28, a.r-0.5)
            + circulation(n, normalize(vec3f(-0.81,-0.32,0.52)), 0.45, b.a-0.5)
            + circulation(n, normalize(vec3f(0.54,-0.61,0.76)), 0.36, a.a-0.5);
    let wind = cross(F.spin, n) + jet + cross(n, a.gba - 0.5) * 17.0 + low.xyz;
    // Accelerate synoptic time only. The resolved detail moves in real metres.
    let dt = max(F.climate_step, 0.0);
    let from_ = normalize(n - wind * (dt * 64.0 / RADIUS));
    let previous = textureSampleLevel(old, linear_, from_, 0.0);
    let sun = max(0.0, dot(n, F.sun));
    let heat = 0.76 - 0.54 * n.y * n.y + 0.21 * sun - 0.000055 * elevation;
    let start = F.climate_step < 0.0;
    let temperature = select(mix(previous.b, heat, 1.0 - exp(-0.055 * dt)), heat, start);
    let upslope = select(clamp((elevation - previous.a) / 950.0, -1.0, 1.0), 0.0, start);
    let supply = clamp(0.51 + (a.r - 0.5) * 0.69 + (b.r - 0.5) * 0.32
                         - arid * 0.12 + 0.085 * mountain + low.w, 0.10, 0.98);
    let total = select(mix(previous.r + previous.g, supply, 1.0 - exp(-dt * 0.023)), supply, start);
    let capacity = 0.235 + 0.32 * temperature - 0.085 * mountain - 0.15 * upslope;
    let target_ = max(total - capacity, 0.0);
    let rate = select(0.08, 0.19, target_ > previous.g);
    let liquid = min(total, select(mix(previous.g, target_, 1.0 - exp(-rate * dt)), target_, start));
    textureStore(cells, id.xy, i32(id.z), vec4f(total - liquid, liquid, temperature, elevation));
}
