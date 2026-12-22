// A compact Eulerian patch, attached to the emitter rather than the eye.
// Velocity in metres per second, density in the fourth channel. Pressure in
// cell units so the divergence and gradient operators have matching scales.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var flow : texture_3d<f32>;
@group(0) @binding(2) var linear_ : sampler;
@group(0) @binding(3) var grain : texture_3d<f32>;
@group(0) @binding(4) var repeat_ : sampler;
@group(0) @binding(5) var terrain : texture_2d<f32>;
@group(0) @binding(6) var written : texture_storage_3d<rgba16float, write>;
@group(0) @binding(7) var pressure : texture_3d<f32>;
@group(0) @binding(8) var next : texture_storage_3d<rg32float, write>;
@group(0) @binding(9) var<storage, read_write> occupied : array<atomic<u32>>;
var<workgroup> smoky : atomic<u32>;

const X = vec3i(1,0,0);
const Y = vec3i(0,1,0);
const Z = vec3i(0,0,1);

@compute @workgroup_size(4,4,4)
fn advect(@builtin(global_invocation_id) id: vec3u) {
    let uv = (vec3f(id) + 0.5) / vec3f(textureDimensions(written));
    let p = (uv - SMOKE_ORIGIN) * SMOKE_SIZE;
    let floor_ = textureSampleLevel(terrain, linear_, p.xz / 8.0 + 0.5, 0.0).b;
    let above = p.y - floor_;
    if (above < 0.0) { textureStore(written, id, vec4f(0.0)); return; }
    let dt = abs(F.smoke_dt);
    let initial = textureLoad(flow, id, 0).xyz;
    let mid = textureSampleLevel(flow, linear_, uv - initial * (0.5*dt/SMOKE_SIZE), 0.0).xyz;
    let source = uv - mid * (dt/SMOKE_SIZE);
    let advected = textureSampleLevel(flow, linear_, source, 0.0);
    let old = select(advected, vec4f(0.0), F.smoke_dt < 0.0);
    let t = F.smoke_time;
    let gust = textureSampleLevel(grain, repeat_, p * 0.12 - vec3f(0.02,0.16,0.0)*t, 0.0);
    let shear = textureSampleLevel(grain, repeat_, p * 0.38 + gust.gba * 0.16 - vec3f(0.0,0.41,0.0)*t, 0.0);
    let swirl = (gust.arg - 0.5) * 4.8 + (shear.rag - 0.5) * 3.0;
    let wind = F.smoke_wind * (0.048 + 0.12 * smoothstep(0.0, 2.0, max(0.0, p.y)));
    let inlet = p - vec3f(0.055*sin(t*3.7), 0.06, 0.04*cos(t*5.0));
    let flux = exp(-dot(inlet, inlet) * 46.0) * (0.78 + 0.35 * sin(t * 8.0));
    var velocity = mix(old.xyz, vec3f(wind.x, 0.18, wind.y), 1.0 - exp(-dt*1.2));
    velocity += dt * (swirl + vec3f(0.0, clamp(old.w * 3.2, 0.0, 3.0) + 11.0*flux, 0.0));
    velocity.y = max(velocity.y, -above / max(0.001,dt));
    let edge = max(abs(uv - 0.5) - 0.36, vec3f(0.0));
    let loss = exp(-dt * (0.53 + 850.0 * dot(edge,edge)));
    // Recover some of the thin filaments lost to trilinear advection.
    // A local extremum limiter prevents negative densities and overshoot.
    var soot = old.w;
    if (soot > 0.001) {
        let cell = 1.0 / vec3f(textureDimensions(flow));
        let x = vec3f(cell.x,0,0);
        let y = vec3f(0,cell.y,0);
        let z = vec3f(0,0,cell.z);
        let l = vec3f(textureSampleLevel(flow,linear_,source-x,0.0).a,
                      textureSampleLevel(flow,linear_,source-y,0.0).a,
                      textureSampleLevel(flow,linear_,source-z,0.0).a);
        let r = vec3f(textureSampleLevel(flow,linear_,source+x,0.0).a,
                      textureSampleLevel(flow,linear_,source+y,0.0).a,
                      textureSampleLevel(flow,linear_,source+z,0.0).a);
        let bound = max(l,r);
        let sharpen = dot(vec3f(2.0*soot)-l-r, vec3f(0.075));
        soot = clamp(soot + sharpen, 0.0, max(soot,max(bound.x,max(bound.y,bound.z))));
        velocity += dt * 4.8 * cross(r-l, vec3f(0.0,1.0,0.0));
    }
    let density = min(3.0, soot * loss + flux * dt * 22.0);
    textureStore(written, id, vec4f(clamp(velocity, vec3f(-4.0), vec3f(4.0)), density));
}

fn velocity(p: vec3i) -> vec3f {
    return textureLoad(flow, clamp(p, vec3i(0), vec3i(textureDimensions(flow)) - 1), 0).xyz;
}
@compute @workgroup_size(4,4,4)
fn divergence(@builtin(global_invocation_id) id: vec3u) {
    let c = vec3i(id);
    let d = (velocity(c+X).x - velocity(c-X).x + velocity(c+Y).y - velocity(c-Y).y
           + velocity(c+Z).z - velocity(c-Z).z) * 0.5;
    textureStore(next, c, vec4f(0.0, d, 0.0, 0.0));
}
fn phi(p: vec3i) -> f32 {
    return textureLoad(pressure, clamp(p, vec3i(0), vec3i(textureDimensions(pressure)) - 1), 0).r;
}
@compute @workgroup_size(4,4,4)
fn relax(@builtin(global_invocation_id) id: vec3u) {
    let c = vec3i(id);
    let neighbours = phi(c+X) + phi(c-X) + phi(c+Y) + phi(c-Y) + phi(c+Z) + phi(c-Z);
    let d = textureLoad(pressure, c, 0).y;
    textureStore(next, c, vec4f((neighbours - d) / 6.0, d, 0.0, 0.0));
}
@compute @workgroup_size(4,4,4)
fn project(@builtin(global_invocation_id) id: vec3u, @builtin(workgroup_id) block: vec3u,
           @builtin(local_invocation_index) lane: u32) {
    let c = vec3i(id);
    let grad = vec3f(phi(c+X)-phi(c-X), phi(c+Y)-phi(c-Y), phi(c+Z)-phi(c-Z)) * 0.5;
    let a = textureLoad(flow, c, 0);
    textureStore(written, id, vec4f(a.xyz - grad, a.w));
    // particles() rejects the unwarped trilinear sample at 0.0001.
    if (a.w > 0.00009) { atomicOr(&smoky,1u); }
    workgroupBarrier();
    if (lane == 0u && atomicLoad(&smoky) != 0u) {
        atomicOr(&occupied[block.x + block.y * (textureDimensions(flow).x / 4u)],1u << block.z);
    }
}
