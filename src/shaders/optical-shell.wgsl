// A ray is parameterised in metres. For a distant observer use signed
// distance from closest approach, so the precision of a short chord does
// not depend on how much vacuum preceded it.
struct OpticalRay {
    origin: vec3f,
    dir: vec3f,
    offset: f32,
    b: f32,
    height: f32,
}

// Callers with a known impact vector (for instance a finite light
// connection in a planetary frame) need never round a distant endpoint.
fn anchored_ray(impact: vec3f, dir: vec3f, offset: f32) -> OpticalRay {
    return OpticalRay(impact,dir,offset,0.0,length(impact)-PAGE_RADIUS);
}

fn optical_ray(origin: vec3f, height: f32, dir: vec3f) -> OpticalRay {
    let b = dot(origin,dir);
    if (height>200000.0) {
        let anchor = cross(dir,cross(origin,dir));
        return anchored_ray(anchor,dir,-b);
    }
    return OpticalRay(origin,dir,0.0,b,height);
}

fn path_height(ray: OpticalRay, t: f32) -> f32 {
    if (ray.offset!=0.0) { return length(ray.origin+ray.dir*t)-PAGE_RADIUS; }
    let q = t*(t+2.0*ray.b)+ray.height*(2.0*PAGE_RADIUS+ray.height);
    return q/(sqrt(max(0.0,q+PAGE_RADIUS*PAGE_RADIUS))+PAGE_RADIUS);
}

// A miss collapses to closest approach. Use the product of the roots
// for the short distance, including for an observer inside the shell.
fn shell_crossings(ray: OpticalRay, height: f32) -> vec2f {
    let c = (ray.height-height)*(2.0*PAGE_RADIUS+ray.height+height);
    let disc = ray.b*ray.b-c;
    if (disc<=0.0) { return vec2f(-ray.b); }
    let far = -ray.b-select(-sqrt(disc),sqrt(disc),ray.b>=0.0);
    let near = c/far;
    return vec2f(min(near,far),max(near,far));
}

fn active_heights(rates: vec2f) -> vec2f {
    let cloud = F.cloud_base+vec2f(0.0,F.cloud_depth);
    let mist = F.fog_top-vec2f(F.fog_depth,0.0);
    if (rates.x<=0.0) { return mist; }
    if (rates.y<=0.0) { return cloud; }
    return vec2f(min(mist.x,cloud.x),max(mist.y,cloud.y));
}

// The inner sphere removes an open interval. Both remaining branches
// can be visible on a tangent. Never integrate through the solid planet.
fn path_branches(ray: OpticalRay, extent: vec2f, heights: vec2f) -> vec4f {
    return local_branches(ray,extent-ray.offset,heights);
}

fn local_branches(ray: OpticalRay, extent: vec2f, heights: vec2f) -> vec4f {
    let outer = shell_crossings(ray,heights.y+EARTH_CEILING);
    let inner = shell_crossings(ray,heights.x);
    let sea = shell_crossings(ray,0.0);
    let start = max(outer.x,extent.x);
    var end = min(outer.y,extent.y);
    if (sea.x<sea.y && sea.x>=-ray.offset) { end = min(end,sea.x); }
    return vec4f(start,min(end,inner.x),max(start,inner.y),end);
}

// Flatten both branches into a single loop. Divide each branch
// evenly so that reversing the direction preserves window boundaries.
struct PathWindows {
    start: vec2f,
    step: vec2f,
    split: u32,
    count: u32,
}
fn path_windows(arcs: vec4f) -> PathWindows {
    let lengths = max(vec2f(0.0),arcs.yw-arcs.xz);
    let counts = ceil(lengths/PATH_WINDOW);
    return PathWindows(arcs.xz,lengths/max(vec2f(1.0),counts),u32(counts.x),u32(counts.x+counts.y));
}
fn path_window(path: PathWindows, i: u32) -> vec2f {
    let right = i>=path.split;
    let first = select(i,i-path.split,right);
    let origin = select(path.start.x,path.start.y,right);
    let size = select(path.step.x,path.step.y,right);
    return origin+size*(f32(first)+vec2f(0.0,1.0));
}

// A 20 km chord projects at most 0.75 texels from its centre on one
// 384-square face. The coarsest regional interpolation adds <0.54 texels.
// Crossing a face or losing a local page uses the wider, pinned parent.
const PATH_WINDOW = 20000.0;
fn path_envelope(n: vec3f) -> vec4f {
    let cube = cube_coordinates(n);
    let tile = min(vec2u(95u),vec2u(cube.xy*96.0));
    return textureLoad(world,optical_tile(vec3u(tile,u32(cube.z))),0);
}

struct ShellFit {
    range_: vec2f,
    near: vec4f,
    far: vec4f,
    delta: vec4f,
    residual: f32,
}

// Intersect the affine secant with the entire angular height envelope.
// For a convex radial profile the secant overestimates true height by
// at most length²/(8*r_min). The bound is independent of fit quality.
fn fit_shell(ray: OpticalRay, range_: vec2f, heights: vec2f) -> ShellFit {
    var fit: ShellFit;
    let span = range_.y-range_.x;
    let normal = normalize(ray.origin+ray.dir*(0.5*(range_.x+range_.y)));
    let limits = path_envelope(normal);
    let centre = tail_air(normal);
    let speed = length(cross(normal,ray.dir));
    // A component of the cube projection moves at most sqrt(6)*192/R
    // texels per transverse metre. Account for filter rounding at both ends.
    let bound = dot(limits.zw,vec2f(0.000038*span*speed+0.01));
    let variation = select(bound,EARTH_CEILING,limits.z>=EARTH_CEILING);
    let slab = vec2f(max(limits.x,centre.a-variation),min(limits.y,centre.a+variation));
    let y = vec2f(path_height(ray,range_.x),path_height(ray,range_.y));
    let support_ = heights+slab+vec2f(-8.0,8.0+span*span/50000000.0);
    if (max(y.x,y.y)<support_.x || min(y.x,y.y)>support_.y) { return fit; }
    fit.range_ = range_;
    if (abs(y.y-y.x)>0.01) {
        let f = saturate((support_-y.x)/(y.y-y.x));
        fit.range_ = range_.x+span*vec2f(min(f.x,f.y),max(f.x,f.y));
    }
    // Measure the surplus at the centre of the clipped support.
    let a = ray.origin+ray.dir*fit.range_.x;
    let b = ray.origin+ray.dir*fit.range_.y;
    return fit_column(fit.range_,a,b,speed*(fit.range_.y-fit.range_.x),heights,false);
}

fn read_column(n: vec3f, regional: bool) -> vec4f {
    if (regional) { return air_column(n); }
    return tail_air(n);
}

fn fit_column(range_: vec2f, a: vec3f, b: vec3f, transverse: f32,
              heights: vec2f, regional: bool) -> ShellFit {
    var fit: ShellFit;
    fit.range_ = range_;
    if (transverse>=9000.0) { fit.residual = 1.0; return fit; }
    fit.near = read_column(normalize(a),regional);
    fit.far = read_column(normalize(b),regional);
    // Quadratic surplus over the inherited affine column. A large
    // surplus or a long transverse arc returns to the exact VT field.
    let middle = read_column(normalize(a+b),regional);
    fit.delta = middle-0.5*(fit.near+fit.far);
    let vertical = abs(fit.delta.a)/max(4.0,0.02*(heights.y-heights.x));
    let water = 80.0*max(abs(fit.delta.x),abs(fit.delta.y));
    let defect = max(max(vertical,water),transverse/9000.0);
    fit.residual = smoothstep(0.6,1.0,defect);
    return fit;
}

fn path_column(fit: ShellFit, n: vec3f, t: f32, regional: bool) -> vec4f {
    var state = mix(fit.near,fit.far,t)+4.0*t*(1.0-t)*fit.delta;
    state = max(state,vec4f(0.0));
    if (fit.residual>0.0) { state = mix(state,read_column(n,regional),fit.residual); }
    return state;
}

// Along a tangent beam height is quadratic, as is the fitted datum.
// For each the difference from its secant is bounded by the midpoint
// surplus. Subtracting a datum clamped at sea level takes the smaller
// of two heights. Bound both before taking that minimum.
fn column_bounds(y: vec2f, datum: vec2f, sag: f32, surplus: f32) -> vec2f {
    let raw = y-datum;
    let drop = sag+surplus;
    let bottom = min(min(y.x,y.y)-sag,min(raw.x,raw.y)-max(0.0,drop));
    let top = min(max(y.x,y.y),max(raw.x,raw.y)-min(0.0,drop));
    return vec2f(bottom,top);
}

// The child changes the height derivative as well as the height. This
// common measure also applies to projected shadows and secondary rays.
fn path_rise(fit: ShellFit, t: f32, fraction: f32, dy: f32) -> f32 {
    let slope = fit.far.a-fit.near.a+4.0*(1.0-2.0*t)*fit.delta.a;
    return abs(dy-(1.0-fit.residual)*slope*fraction);
}

struct PathSample {
    point: vec3f,
    up: vec3f,
    height: f32,
    air: vec4f,
    sigma: vec2f,
    band: vec4f,
}

// Integrate both profiles with the same footprint and the same fitted
// column for a camera event, a light interval or a secondary visibility query.
fn path_sample(ray: OpticalRay, fit: ShellFit, t: f32, fraction: f32,
               footprint: f32, rates: vec2f, coarse: bool) -> PathSample {
    let at = mix(fit.range_.x,fit.range_.y,t);
    let point = ray.origin+ray.dir*at;
    let up = normalize(point);
    let h = path_height(ray,at);
    let air = path_column(fit,up,t,false);
    let ds = fraction*(fit.range_.y-fit.range_.x);
    let rise = path_rise(fit,t,fraction,ds*dot(ray.dir,up));
    // Both bases use the fitted datum outside the regional chart.
    // Reject the gap between decks before fetching the two drift octaves.
    let relative = h-air.a;
    let half_rise = 0.5*rise;
    let cloud = rates.x>0.0 && relative+half_rise>=F.cloud_base &&
                relative-half_rise<=F.cloud_base+F.cloud_depth;
    let mist = rates.y>0.0 && relative+half_rise>=F.fog_top-F.fog_depth &&
               relative-half_rise<=F.fog_top;
    if (!cloud && !mist) { return PathSample(); }
    let wind = cross(F.world_drift,up);
    // Outside the local chart the global procedural parent is resident
    // in every direction. No regional page walk per optical event.
    let band = weather_band(up*PAGE_RADIUS-wind,footprint);
    let water_ = globe_interval(up,point-wind,h,rise,air,air.a,footprint,rates,coarse,band,true);
    return PathSample(point,up,h,air,water_,band);
}
