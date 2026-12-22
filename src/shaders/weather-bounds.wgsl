//! uses weather-page-grid weather-tree
// Bound a whole family against its parent after texture quantisation.
// In (x,y) the z primitive is bilinear. Its four nonzero quadratic
// Bernstein controls give both its range and transverse derivative bounds.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var vertices : texture_3d<f32>;
@group(0) @binding(2) var<storage,read_write> envelopes : array<OpticalBounds>;

fn vertex(i: vec3u) -> vec2f { return textureLoad(vertices,i,0).xy; }
fn largest(v: vec4f) -> f32 { return max(max(v.x,v.y),max(v.z,v.w)); }

@compute @workgroup_size(4,4,4)
fn main(@builtin(global_invocation_id) thread: vec3u) {
    let cell = vec3u(thread.xy,thread.z%16u);
    if (any(cell >= vec3u(15))) { return; }
    let level = TREE_FINE+1u+thread.z/16u;
    let s = tree_size(level);
    let delta = tree_origin(level,s)-tree_origin(level-1u,2.0*s);
    let p = vec3u(round(delta/s))+cell+field_offset(level-1u);
    let base = 2u*cell+field_offset(level);
    let dx = vec3u(1,0,0);
    let dy = vec3u(0,1,0);
    let dz = vec3u(0,0,1);
    let a = vec4f(vertex(p),vertex(p+dz));
    let b = vec4f(vertex(p+dx),vertex(p+dx+dz));
    let c = vec4f(vertex(p+dy),vertex(p+dy+dz));
    let d = vec4f(vertex(p+dx+dy),vertex(p+dx+dy+dz));
    var peak = vec2f(0.0);
    var high = vec2f(0.0);
    var lo = 0.0;
    var hi = 0.0;
    var grad = vec2f(0.0);
    var opposite = 0.0;
    var row: array<vec4f,3>;
    var prev = vec4f(0.0);
    for (var y=0u; y<3u; y++) {
        for (var x=0u; x<3u; x++) {
            let f = 0.5*vec2f(f32(x),f32(y));
            let q = mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
            let i = base+vec3u(x,y,0);
            let v0 = vertex(i);
            let v1 = vertex(i+dz);
            let v2 = vertex(i+2u*dz);
            let r0 = v0-q.xy;
            let r1 = v1-0.5*(q.xy+q.zw);
            let r2 = v2-q.zw;
            high = max(high,max(v0,max(v1,v2)));
            peak = max(peak,max(abs(r0),max(abs(r1),abs(r2))));
            let k = vec3f(r0.x+r0.y,r1.x+r1.y,r2.x+r2.y)*(0.25*s);
            let h = k.x+k.y;
            let poly = vec4f(k.x,h,h+k.y,h+k.y+k.z);
            hi = max(hi,largest(poly));
            lo = min(lo,-largest(-poly));
            opposite = max(opposite,abs(poly.w));
            if (x>0u) { grad.x = max(grad.x,largest(abs(poly-prev))); }
            if (y>0u) { grad.y = max(grad.y,largest(abs(poly-row[x]))); }
            row[x] = poly;
            prev = poly;
        }
    }
    envelopes[tree_id(cell,level)] = OpticalBounds(peak,high,vec4f(hi-lo,grad*(2.0/s),opposite));
}
