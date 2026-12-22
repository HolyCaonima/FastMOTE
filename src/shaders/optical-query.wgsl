// A finite query addresses one immutable frame. Positions are eye-relative
// Earth axes in metres. The footprint is radius + slope * distance.
// Set a positive optical target to locate a green-channel collision.
struct OpticalQuery {
    origin: vec3f,
    start: f32,
    direction: vec3f,
    end: f32,
    width: f32,
    slope: f32,
    tolerance: vec2f,
    collision: f32,
    position_error: f32,
    background: f32,
    flags: u32,
}
const WITH_LIGHT = 1u;
const WITH_AIR = 2u;
const WITH_WATER = 4u;
const WITH_SMOKE = 8u;

struct OpticalResult {
    radiance: vec3f,
    distance: f32,
    transmission: vec3f,
    status: u32,
    estimate: vec2f,
    pieces: u32,
    splits: u32,
    lattice: u32,
    jumps: u32,
    material: u32,
    lighting: u32,
}
const COLLISION = 1u;
const SOLID = 2u;
const UNRESOLVED = 4u;
const INCOMPLETE = 8u;
const ESTIMATED = 16u;
const INVALID_RAY = 32u;

// The full colour response and collision inversion keep optical depth,
// avoiding log(0) on a ray that starts inside an opaque cloud.
struct Trial {
    depth: vec3f,
    source: vec3f,
    bound: f32,
    unresolved_water: f32,
}

fn transport_piece(q: OpticalQuery, line: OpticalRay, span: vec2f,
                   budget: f32, soot: f32, stats: ptr<function,OpticalResult>) -> Trial {
    let ds = span.y-span.x;
    let t = 0.5*(span.x+span.y);
    let rel = q.origin+line.dir*(t+line.offset);
    let point = line.origin+line.dir*t;
    let n = normalize(point);
    let height = path_height(line,t);
    let width = max(0.0,q.width+(t+line.offset)*q.slope);
    let h0 = path_height(line,span.x);
    let h1 = path_height(line,span.y);
    var air: Medium;
    if ((q.flags&WITH_AIR)!=0u) {
        let sag = max(0.0,0.5*(h0+h1)-height);
        air = linear_air((h0-sag*(2.0/3.0))*0.001,(h1-sag*(2.0/3.0))*0.001);
    }
    var water = 0.0;
    var procedural = true;
    var bound = 0.0;
    if ((q.flags&WITH_WATER)!=0u && height<=F.land_limit+0.5*ds) {
        let rates = vec2f(F.cloud_density,F.fog_density);
        var sigma = vec2f(0.0);
        if (tree_max(rel)+ds*0.5<=WEATHER_RANGE && weather_on()) {
            let value = water_interval(rel,line.dir*ds,h1-h0,width,budget);
            sigma = value.xy;
            if (value.z>=0.0) {
                bound = value.z;
                procedural = false;
                (*stats).lattice++;
                if (value.w>=2.0) { (*stats).jumps++; }
            }
        } else {
            let wind = cross(F.world_drift,n);
            let column = tail_air(n);
            sigma = globe_layers(n,point-wind,height,abs(h1-h0),column,column.a,width,rates,width>=170.0);
        }
        water = (sigma.x+sigma.y)*ds;
        (*stats).material++;
    }
    let depth = air.lost*(ds*0.001)+water+soot;
    let raw = select(0.0,water,procedural);
    if ((q.flags&WITH_LIGHT)==0u || all(depth==vec3f(0.0))) {
        return Trial(depth,vec3f(0.0),bound,raw);
    }
    // Sum scattering coefficients times incident radiance before
    // normalising by the combined extinction, separately in each band.
    let mu = dot(n,F.sun);
    let nu = clamp(dot(line.dir,F.sun),-1.0,1.0);
    let h = height*0.001;
    var visibility = 1.0;
    if ((q.flags&(WITH_SMOKE|WITH_WATER))==(WITH_SMOKE|WITH_WATER)) {
        visibility = planet_shadow(rel,h,mu);
    } else if ((q.flags&WITH_WATER)!=0u && mu>0.0) {
        visibility = exp(-solar_tau(point,height,mu,max(width,1.0),vec2f(F.cloud_density,F.fog_density)));
    } else if ((q.flags&WITH_SMOKE)!=0u) {
        visibility = exp(-plume_tau(rel));
    }
    let sun = SUN_POWER*sun_through(h,mu)*visibility;
    var ambient = SUN_POWER*many_at(h,mu)+NIGHT;
    if (F.plume>0.0 && (q.flags&(WITH_WATER|WITH_SMOKE))==(WITH_WATER|WITH_SMOKE)) {
        let local = SMOKE_ORIGIN+(weather_vector(rel)-F.smoke_site)/SMOKE_SIZE;
        let weight = incident_weight(incident_light,local);
        if (weight>0.0) {
            ambient = mix(ambient,incident_mean(incident_light,level_,local),weight);
        }
    }
    let phase = water_phase(nu);
    let carbon = CARBON_ALBEDO*soot;
    let beam = (air.gas*gas_phase(nu)+air.dust*dust_phase(nu))*(ds*0.001)
               +water*phase+carbon*hg(nu,F.smoke_g);
    let scatter = (air.gas+air.dust)*(ds*0.001)+water+carbon;
    (*stats).lighting++;
    return Trial(depth,(beam*sun+scatter*ambient)/max(depth,vec3f(1e-20)),bound,raw);
}

fn trace_response(v: Trial) -> OpticalResponse {
    return OpticalResponse(optical_weight(v.depth)*v.source,v.depth);
}

// Choose a new interval only after committing its predecessor. Distances
// before the atmospheric shell cost no samples. The finite endpoint,
// either edge of the plume and the planet are explicit events.
fn trace_optics(request: OpticalQuery) -> OpticalResult {
    var out: OpticalResult;
    out.transmission = vec3f(1.0);
    out.distance = request.end;
    if (request.end<request.start || dot(request.direction,request.direction)==0.0 ||
        request.width<0.0 || request.width+request.slope*request.start<0.0 ||
        request.width+request.slope*request.end<0.0 || request.background<0.0 ||
        any(request.tolerance<vec2f(0.0)) || request.position_error<=0.0) {
        out.status = INVALID_RAY;
        return out;
    }
    if (request.start==request.end) { return out; }
    if ((request.flags&(WITH_AIR|WITH_WATER|WITH_SMOKE))==0u) { return out; }
    var q = request;
    q.direction = normalize(q.direction);
    q.origin += q.direction*q.start;
    q.width += q.slope*q.start;
    let h = F.high*1000.0;
    let radial = q.origin-F.middle;
    let more = h*(2.0*PAGE_RADIUS+h)+dot(q.origin,q.origin-2.0*F.middle);
    let height = more/(length(radial)+PAGE_RADIUS);
    let line = optical_ray(radial,height,q.direction);
    let shell = shell_crossings(line,AIR*1000.0);
    let sea = shell_crossings(line,0.0);
    let extent = vec2f(0.0,q.end-q.start)-line.offset;
    var a = max(extent.x,shell.x);
    var end = min(extent.y,shell.y);
    if (sea.y>sea.x && sea.y>extent.x && sea.x<end) {
        end = max(sea.x,extent.x);
        out.distance = end+line.offset+q.start;
        out.status |= SOLID;
    }
    if (a>=end) { return out; }
    out.status |= ESTIMATED;
    let local = soot_path(weather_vector(q.origin),weather_vector(q.direction),vec2f(0.0,q.end-q.start));
    let edges = vec2f(local.t,local.end)-line.offset;
    // With no air or water there is no work before or after the box.
    // Do not debit a kilometre of vacuum to the plume's error budget.
    let compact = (q.flags&(WITH_WATER|WITH_AIR))==0u;
    if (compact) {
        a=max(a,edges.x);
        end=min(end,edges.y);
        if (a>=end) { return out; }
    }
    var prefix = OpticalResponse();
    var upper = 1.0;
    let length_m = end-a;
    var proposed = length_m;
    // A rejected interval leaves a valid integral for its front half.
    // Reuse only with identical endpoints and a sufficient budget.
    var cached: Trial;
    var cached_end = a;
    var cached_cost = 0.0;
    let hit = q.collision>0.0;
    let lighting = (q.flags&WITH_LIGHT)!=0u;
    // Only an unknown mean or a varying source needs two half trials.
    let test_halves = !compact || lighting;
    let smoke_dir = weather_vector(q.direction);
    for (var visit=0u; visit<16384u && a<end; visit++) {
        var limit = end;
        if ((q.flags&WITH_SMOKE)!=0u) {
            if (edges.x>a) { limit=min(limit,edges.x); }
            if (edges.y>a) { limit=min(limit,edges.y); }
        }
        // Limit the support of an unknown procedural band. A height
        // envelope permits much longer intervals through the air alone.
        let width = max(0.0,q.width+(a+line.offset)*q.slope);
        var cap = PATH_WINDOW;
        if ((q.flags&WITH_WATER)!=0u) {
            let outside = max(0.0,path_height(line,a)-F.land_limit);
            cap = max(outside,max(24.0,2.0*width));
        }
        let b = min(limit,a+min(proposed,cap));
        let mid = 0.5*(a+b);
        if (b<=a) { break; }
        let ds = b-a;
        let remaining = max(vec2f(0.0),q.tolerance-out.estimate);
        let budget = min(0.00018,0.25*q.tolerance.x*(ds/length_m)/max(upper,1e-12));
        // Smoke depth is an additive polynomial integral. Advance one
        // cursor through both halves. The whole source still gets an
        // independent sample, but never traces those cells a second time.
        let halves = test_halves && a<mid && mid<b;
        var mass = vec2f(0.0);
        if ((q.flags&WITH_SMOKE)!=0u && a<edges.y && b>edges.x) {
            let start = weather_vector(q.origin+q.direction*(a+line.offset));
            var path = soot_path(start,smoke_dir,vec2f(0.0,ds));
            if (halves) { mass.x=advance_soot(&path,mid-a).x; }
            mass.y=advance_soot(&path,ds).x;
        }
        var whole_ = cached;
        if (cached_end!=b || cached_cost>budget) {
            whole_ = transport_piece(q,line,vec2f(a,b),budget,mass.x+mass.y,&out);
        }
        var left = whole_;
        var right: Trial;
        if (halves) {
            left = transport_piece(q,line,vec2f(a,mid),0.5*budget,mass.x,&out);
            right = transport_piece(q,line,vec2f(mid,b),0.5*budget,mass.y,&out);
        } else if (test_halves && ds>q.position_error) {
            out.status |= UNRESOLVED;
        }
        let pair = compose_optics(trace_response(left),trace_response(right));
        let depth = min(pair.depth.x,min(pair.depth.y,pair.depth.z));
        var end_error = tree_max(pair.depth-whole_.depth)+left.bound+right.bound;
        let prefix_error = tree_max(left.depth-0.5*whole_.depth)+left.bound;
        // Two agreeing means can straddle a thin thread. On procedural
        // water also charge the observed half-chord imbalance. Its
        // influence decays once both samples lie within the footprint.
        let raw = max(whole_.unresolved_water,left.unresolved_water+right.unresolved_water);
        if (raw>0.0) {
            // The unresolved thread octave has one metre texels. Charge
            // midpoint curvature at the larger of that and the footprint.
            // This is an estimate, not a bound on a warped noise field.
            let ratio = ds/max(1.0,width);
            let imbalance = 0.5*abs(left.unresolved_water-right.unresolved_water);
            end_error += max(imbalance*min(1.0,ratio)/3.0,raw*min(1.0,ratio*ratio/24.0));
        }
        let change = tree_max(left.source-right.source);
        let residual = tree_max(0.5*(left.source+right.source)-whole_.source);
        var error = transport_error(depth,tree_max(pair.depth),end_error,prefix_error,change,residual,
                                    max(q.background,tree_max(right.source)));
        error.y = max(error.y,tree_max(pair.light-trace_response(whole_).light));
        if (!lighting) { error.y=0.0; }
        error *= upper;
        let crossing = hit && prefix.depth.y+pair.depth.y>=q.collision;
        // Once a term cannot be resolved, keep charging it. Spending
        // the last ulp of the budget must not force the whole suffix
        // to the smallest possible step and lose the receiver.
        let share = ds/(end-a);
        let allowance = max(remaining*max(0.015625,share),q.tolerance*(ds/length_m));
        let refine = any(error>allowance) || crossing;
        if (refine && ds>q.position_error && mid>a && mid<b) {
            cached=left;
            cached_end=select(a,mid,halves);
            cached_cost=0.5*budget;
            proposed=0.5*ds;
            out.splits++;
            continue;
        }
        if (any(error>remaining) || (crossing && ds>q.position_error)) { out.status |= UNRESOLVED; }
        cached_end=a;
        out.estimate+=error;
        out.pieces++;
        prefix=compose_optics(prefix,pair);
        upper*=exp(-max(0.0,depth-end_error));
        if (crossing) {
            out.status = (out.status & ~SOLID) | COLLISION;
            out.distance = b+line.offset+q.start;
            a=end;
            break;
        }
        // The midpoint remainder scales cubically, its length allowance
        // linearly. Doubling on every acceptance otherwise rejects the
        // same candidate again for every adjacent patch of smooth water.
        let grow = raw==0.0 || all(4.0*error<=allowance);
        proposed=select(ds,2.0*ds,grow);
        a=b;
    }
    if (a<end) {
        out.status |= INCOMPLETE;
        out.distance = a+line.offset+q.start;
    }
    out.radiance=prefix.light;
    out.transmission=exp(-prefix.depth);
    return out;
}
