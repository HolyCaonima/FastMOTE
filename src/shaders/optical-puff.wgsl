// A compact radial basis is independent of cell size. Its quartic
// restriction vanishes with zero slope at either edge. Positions in
// this file are relative to the plume emitter in tangent metres.
fn puff(i: u32) -> vec4f {
    return select(select(F.puff0,F.puff1,i==1u),select(F.puff2,F.puff3,i==3u),i>=2u);
}
fn puff_at(p: vec3f) -> f32 {
    var density = 0.0;
    for (var i=0u; i<F.puff_count; i++) {
        let k = puff(i);
        let x = (p-k.xyz)/k.w;
        let a = max(0.0,1.0-dot(x,x));
        density += F.puff_rate[i]*a*a;
    }
    return density;
}
fn puff_chord(o: vec3f, d: vec3f, interval: vec2f) -> vec2f {
    var sum = vec2f(0.0);
    for (var i=0u; i<F.puff_count; i++) {
        let k = puff(i);
        let x = k.xyz-o;
        let t = dot(x,d);
        let r = (x-t*d)/k.w;
        let h = 1.0-dot(r,r);
        if (h<=0.0) { continue; }
        let half_ = k.w*sqrt(h);
        let a = max(interval.x,t-half_);
        let b = min(interval.y,t+half_);
        if (b<=a) { continue; }
        let mid = (a+b)*0.5;
        let u = (mid-t)/k.w;
        let w = (b-a)/k.w;
        // (h-(u+w*s)^2)^2 over [-1/2,1/2]. Odd coefficients
        // contribute only to the first moment.
        let v = h-u*u;
        let m = max(0.0,v*v+w*w*((4.0*u*u-2.0*v)/12.0+w*w/80.0));
        let shift = 4.0*u*w*(w*w/80.0-v/12.0);
        sum += (b-a)*F.puff_rate[i]*vec2f(m,clamp(mid*m+(b-a)*shift,a*m,b*m));
    }
    return sum;
}
