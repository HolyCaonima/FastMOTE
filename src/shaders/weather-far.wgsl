//! uses optical-profile light chart air sky sky-view fog-grid weather-space weather-page-grid weather-dictionary weather-detail weather-pages weather-cube weather-virtual weather-globe weather-horizon weather-local weather-density weather-shadow weather-contact weather-visibility weather-scatter weather-air weather-source weather-tree weather-find optical-polynomial optical-water optical-segment optical-shell optical-sun
// WHY: beyond the raster grid, skip clear intervals analytically. Keep depth
// knots so a hill, the sky and a camera inside the cloud can share a column.
// Temporal reconstruction follows the moving water, independently of terrain.
@group(0) @binding(0) var<uniform> F : Frame;
@group(0) @binding(1) var grain : texture_3d<f32>;
@group(0) @binding(2) var repeat_ : sampler;
@group(0) @binding(3) var<uniform> charts : array<Chart, ON_HAND>;
@group(0) @binding(4) var depths : texture_depth_2d_array;
@group(0) @binding(5) var nearer : sampler_comparison;
@group(0) @binding(6) var opacity : texture_3d<f32>;
@group(0) @binding(7) var through : texture_2d<f32>;
@group(0) @binding(8) var many : texture_2d<f32>;
@group(0) @binding(9) var whole : texture_2d_array<f32>;
@group(0) @binding(10) var level_ : sampler;
@group(0) @binding(11) var added : texture_3d<f32>;
@group(0) @binding(12) var left_ : texture_3d<f32>;
@group(0) @binding(13) var near_field : texture_3d<f32>;
@group(0) @binding(14) var last : texture_3d<f32>;
@group(0) @binding(15) var result : texture_storage_3d<rgba16float, write>;
@group(0) @binding(16) var stops : texture_2d<f32>;
@group(0) @binding(17) var shafts : texture_3d<f32>;
@group(0) @binding(18) var climate : texture_2d<f32>;
@group(0) @binding(19) var transport : texture_3d<f32>;
@group(0) @binding(20) var world : texture_3d<f32>;
@group(0) @binding(22) var<uniform> page_table : array<vec4i,PAGE_SLOTS>;
@group(0) @binding(21) var<storage, read> bounds : vec2u;
@group(0) @binding(23) var<storage,read> weather_nodes : array<MediumNode>;
@group(0) @binding(24) var<storage,read> envelopes : array<OpticalBounds>;
@group(0) @binding(25) var medium_atlas : texture_3d<f32>;

// Extend by one column on each side for bilinear reconstruction. Keep the full
// last knot, even when the surface lies only just beyond the previous one.
fn beyond(id: vec2u, size: vec2u) -> f32 {
    var z = 0.0;
    for (var k = 0; k < 9; k++) {
        let c = clamp(vec2i(id) + vec2i(k % 3, k / 3) - 1, vec2i(0), vec2i(size) - 1);
        z = max(z, textureLoad(stops, c, 0).r);
    }
    let layer = far_index(min(z, WEATHER_RANGE));
    return far_edge(u32(ceil(layer)));
}

fn bank_range(beam: vec3f, cloud: bool, limit: f32) -> vec2f {
    if (weather_rate(cloud) == 0.0) { return vec2f(limit, limit); }
    var layer = nominal_span(cloud);
    if (F.planet != 0u) {
        let follow = select(1.0, 1.0 - smoothstep(0.0, 450.0, F.cloud_base), cloud);
        let below = f32(bounds.x) * follow;
        let above = mix(EARTH_CEILING, f32(bounds.y), follow);
        layer += vec2f(-below, below + above);
    }
    // Bound the curved surface by the extreme sagitta over this ray.
    let sag = dot(beam.xz, beam.xz) * limit * limit / 12742000.0;
    let rise = vec2f(layer.x - sag, layer.x + layer.y) - F.fog_origin.y;
    let span = rise / select(beam.y, 1e-6, abs(beam.y) < 1e-6);
    return clamp(vec2f(min(span.x, span.y), max(span.x, span.y)), vec2f(JOIN), vec2f(limit));
}

// Reject a whole knot only when its datum comes entirely from the
// fit. Streamed ground or an unresolved residual can cross either bank.
fn clear_column(fit: ShellFit, beam: vec3f, low: vec2f, high: vec2f) -> bool {
    if (fit.residual>0.0) { return false; }
    let z = fit.range_;
    let cloud = high.x<z.y && high.y>z.x;
    let fog = low.x<z.y && low.y>z.x;
    let outside = max(abs(beam.x),abs(beam.z))*z.x >= 12100.0;
    if (!outside && (fog || F.cloud_base<450.0)) { return false; }
    let curve = dot(beam.xz,beam.xz)/12742000.0;
    let y = F.fog_origin.y+z*(beam.y+z*curve);
    let sag = 0.25*curve*(z.y-z.x)*(z.y-z.x);
    let bounds_ = column_bounds(y,vec2f(fit.near.a,fit.far.a),sag,fit.delta.a);
    let bottom = bounds_.x-1.0;
    let top = bounds_.y+1.0;
    return (!cloud || bottom>F.cloud_base+F.cloud_depth || top<F.cloud_base) &&
           (!fog || bottom>F.fog_top || top<F.fog_top-F.fog_depth);
}

fn reproject(ray: vec3f, depth: f32, edge: f32, sample_: vec4f, count: f32, at_surface: bool) -> vec4f {
    if (F.history <= 0.0 || sample_.a > 0.9999) { return sample_; }
    let up = normalize(-F.middle);
    let height = F.fog_origin.y + dot(ray, up) * depth;
    let cloud = smoothstep(F.fog_top - 0.25 * F.fog_depth, F.fog_top, height);
    let rise = mix(F.deck_motion.x, F.deck_motion.y, cloud);
    let old = ray * depth + F.weather_motion - up * rise;
    let z = dot(F.old_ahead, old);
    if (z < JOIN * 0.8) { return sample_; }
    let uv = F.old_axis + vec2f(dot(old, F.old_right) * F.old_fx, -dot(old, F.old_up) * F.old_fy) / z;
    if (any(uv < vec2f(0.0)) || any(uv > vec2f(1.0))) { return sample_; }
    let old_end = dot(ray * edge + F.weather_motion, F.old_ahead);
    var layer = min(far_index(old_end), f32(FAR_KNOTS));
    if (layer < 0.8) { return sample_; }
    if (at_surface) {
        let old_z = textureSampleLevel(last, level_, vec3f(uv, 1.0), 0.0).x;
        if (abs(old_z - old_end) > 0.012 * old_end) { return sample_; }
        layer = count - 1.0;
    }
    let prior = textureSampleLevel(last, level_, vec3f(uv, (layer - 0.5) / count), 0.0);
    let change = abs(prior.a - sample_.a) + abs(dot(prior.rgb - sample_.rgb, vec3f(0.24, 0.66, 0.10)));
    let weight = F.history * (1.0 - smoothstep(0.055, 0.32, change));
    let band = vec4f(sample_.rgb * 0.25 + 0.016, 0.11);
    return mix(sample_, clamp(prior, sample_ - band, sample_ + band), weight);
}

// The reference heights for the direct and diffuse lobes are common
// to every ray. Only the phase functions depend on view direction.
var<workgroup> day: Daylight;

@compute @workgroup_size(8, 8)
fn main(@builtin(global_invocation_id) id: vec3u, @builtin(local_invocation_index) lane: u32) {
    if (lane==0u) { day = daylight(); }
    workgroupBarrier();
    let size = textureDimensions(result);
    if (any(id.xy >= size.xy)) { return; }
    let uv = (vec2f(id.xy) + 0.5) / vec2f(size.xy);
    let ray = ray_of(uv * vec2f(F.width, F.height));
    let len = length(ray);
    let beam = weather_vector(ray);
    let air_at = haze_address(uv,beam.y/len);
    let limit = WEATHER_RANGE / len;
    let low = bank_range(beam, false, limit);
    let high = bank_range(beam, true, limit);
    let front = min(low.x, high.x);
    let hit = min(WEATHER_RANGE, textureLoad(stops, id.xy, 0).g);
    let end = min(beyond(id.xy, size.xy), max(select(JOIN, low.y, low.y > low.x), select(JOIN, high.y, high.y > high.x)));
    let view = ray/len;
    let phase = horizon_phase(view);
    let near_t = textureSampleLevel(near_field, level_, vec3f(uv, 1.0), 0.0).a;
    let sequence = fract(unit(hash2(id.x,id.y))+f32(F.weather_phase)*0.618034)-0.5;
    let jitter = 0.5+select(0.0,select(0.76,0.58,F.planet!=0u)*sequence,F.history>0.0);
    // Fast spends less on columns. Give each one shorter intervals in
    // occupied air so thin cloud edges survive motion at the coarser grid.
    let air_stride = select(F.weather_step, 0.77, F.weather_step > 1.0);
    var response = vec4f(0.0,0.0,0.0,1.0);
    var moment = 0.0;
    var z = front;
    var out_ = vec4f(0.0, 0.0, 0.0, 1.0);
    var surface_light = out_;
    var surface_moment = 0.0;
    for (var i = 0u; i < FAR_KNOTS; i++) {
        let edge = far_edge(i + 1u);
        let stop = min(edge, end);
        if (z < stop && response.a * near_t > 0.002) {
            // A knot is a regional parent chord. Fit its inherited
            // climate once, even when many optical children need detail.
            var column_: ShellFit;
            var compiled = vec4f(0.0,0.0,-1.0,0.0);
            let left = z;
            let inverse = 1.0/(stop-left);
            if (F.planet!=0u) {
                let mid = ray*(0.5*(left+stop));
                let diff = ray*(stop-left);
                if (chord_support(mid,diff)==0u) {
                    z = stop;
                    textureStore(result,vec3u(id.xy,i),out_);
                    continue;
                }
                let origin = ray*left-F.middle;
                let finish = ray*stop-F.middle;
                column_ = fit_column(vec2f(left,stop),origin,finish,length(beam.xz)*(stop-left),
                                     active_heights(vec2f(F.cloud_density,F.fog_density)),true);
                if (clear_column(column_,beam,low,high)) {
                    z = stop;
                    textureStore(result,vec3u(id.xy,i),out_);
                    continue;
                }
                // Treat the whole knot as a candidate. A surface or a
                // profile boundary inside it needs separate prefixes.
                let low_ok = low.x>=stop || low.y<=left || (low.x<=left && low.y>=stop);
                let high_ok = high.x>=stop || high.y<=left || (high.x<=left && high.y>=stop);
                if ((hit<=left || hit>=stop) && low_ok && high_ok) {
                    compiled = coarse_chord(mid,diff,water_level(mid,diff),0.00018*F.weather_step,3u);
                }
            }
            // Keep a strict work bound even for a grazing ray through two decks.
            let narrow = F.planet != 0u && abs(beam.y) > 0.6 && edge > 18000.0;
            let budget = select(select(24, 44, F.planet != 0u && F.weather_step <= 1.0), 78, narrow);
            for (var j = 0; j < budget + 4 && z < stop; j++) {
                let in_low = z >= low.x && z < low.y;
                let in_high = z >= high.x && z < high.y;
                if (!in_low && !in_high) {
                    z = min(end, min(select(end, low.x, low.x > z), select(end, high.x, high.x > z)));
                    continue;
                }
                let next = min(stop, min(select(stop, low.y, in_low), select(stop, high.y, in_high)));
                // Split at every entrance as well as every exit. A thin bank can
                // begin and end entirely inside a coarse step through a cloud.
                let boundary = min(select(next, low.x, z < low.x), select(next, high.x, z < high.x));
                let until = min(min(next, boundary), select(next, hit, z < hit));
                // A steep ray through the valley pool can cross it in one far
                // step. Bound the vertical stride as well as its world length.
                var fog_here = in_low;
                var climate_at_start = vec4f(0.0);
                var clearance = 0.0;
                var cloud_clearance = 0.0;
                if (F.planet != 0u) {
                    let xz = beam.xz * z;
                    let level = F.fog_origin.y + beam.y*z + dot(xz,xz) / 12742000.0;
                    climate_at_start = path_column(column_,normalize(ray*z-F.middle),(z-left)*inverse,true);
                    let datum = climate_at_start.a;
                    let terrain = globe_land(xz, datum);
                    clearance = select(1e6, max(0.0, abs(level - terrain - F.fog_top + 0.5*F.fog_depth) - 0.5*F.fog_depth), in_low);
                    fog_here = clearance < 90.0;
                    let base = F.cloud_base + mix(terrain,datum,smoothstep(0.0,450.0,F.cloud_base));
                    cloud_clearance = max(0.0,abs(level - base - 0.5*F.cloud_depth) - 0.5*F.cloud_depth);
                }
                var stride_y = select(min(27.0, F.cloud_depth / 24.0), min(9.0, F.fog_depth / 12.0), fog_here);
                if (!in_high && !fog_here) { stride_y = max(stride_y, clearance * 0.5); }
                var step_m = (select(51.0, 27.0, fog_here) + z * 0.011) * F.weather_step / len;
                var clear_m = 0.0;
                if (F.planet != 0u) {
                    let air_step = select(24.0 + z*0.0053, 13.0 + z*0.003, fog_here);
                    let empty = min(clearance,select(clearance,cloud_clearance,in_high));
                    // A safety margin for relief variation. Outside the
                    // streamed chart both bases vary on the much wider cube
                    // lattice. Never jump a depth knot or an opaque endpoint.
                    let broad = max(abs(beam.x),abs(beam.z))*z > 12288.0;
                    clear_m = min(max(0.0, empty - 18.0) * select(0.39,0.78,broad), select(390.0,970.0,broad));
                    step_m = max(air_step * air_stride, clear_m) / len;
                    stride_y = max(stride_y, clear_m);
                }
                let vertical = stride_y * min(F.weather_step, 1.0) / max(abs(beam.y), 0.001);
                let nominal = min(step_m, vertical);
                var dz = min(until - z, max(nominal, (until - z) / max(1.0, f32(budget - j))));
                if (compiled.z>=0.0) { dz=stop-z; clear_m=0.0; }
                if (clear_m > 0.0 && dz * len <= clear_m * 1.001) {
                    z += dz;
                    continue;
                }
                // Density varies faster than illumination. Combine two short
                // intervals at their absorption centroid, without crossing
                // an opaque endpoint, a layer boundary or a depth knot.
                let pair = F.planet != 0u && clear_m == 0.0 && (until - z) > 1.25 * dz && dz * len < 170.0;
                if (pair) { dz = min(until - z, 2.0 * dz); }
                let step = select(dz, 0.5 * dz, pair);
                var at = z + step * jitter;
                var footprint = step * len * select(0.21,0.12,F.planet!=0u);
                var media = vec2f(0.0);
                var front_water = vec2f(0.0);
                var back_water = vec2f(0.0);
                var split_source = false;
                var band = vec4f(0.0);
                if (F.planet != 0u) {
                    footprint = max(footprint, smoothstep(18000.0,WEATHER_RANGE,at*len)*at*len/F.focal);
                    let mid = ray*(z+0.5*dz);
                    let centre = normalize(mid-F.middle);
                    band = weather_band(centre*PAGE_RADIUS-cross(F.world_drift,centre),footprint);
                    if (compiled.z>=0.0) {
                        front_water = compiled.xy;
                        back_water = select(vec2f(0.0),front_water,pair);
                        media = front_water+back_water;
                    } else {
                        // The short pairs resolve the full band. Read its
                        // two octaves from the resident procedural pages.
                        for (var k = 0u; k < select(1u, 2u, pair); k++) {
                            let t = at + f32(k) * step;
                            let rel = ray*t;
                            let n = normalize(rel-F.middle);
                            let position = along_beam(beam,t);
                            let air = path_column(column_,n,(t-left)*inverse,true);
                            let land = globe_land(position.xz,air.a);
                            let rise = step*(beam.y+dot(beam.xz,beam.xz)*t/6371000.0);
                            let density = globe_interval(n,local_phase(rel,n),position.y,abs(rise),air,land,footprint,
                                                        vec2f(F.cloud_density,F.fog_density),false,band,true);
                            if (k==0u) { front_water = density; }
                            else { back_water = density; }
                            media += density;
                        }
                    }
                    // Integrate a two-piece optical prefix. A constant or
                    // distance-linear source needs one query at its weighted
                    // centre. Split a poorly resolved bright/dark transition
                    // without re-evaluating extinction at either child.
                    if (media.x+media.y<=0.0) { z += dz; continue; }
                    let dt = step*len;
                    let u = (front_water.x+front_water.y)*dt;
                    let v = (back_water.x+back_water.y)*dt;
                    let mass = opacity_mass(u+v);
                    let ratio = exp(-u)*opacity_mass(v)/max(mass,1e-8);
                    let centroid = mix(optical_centre(u),1.0+optical_centre(v),ratio);
                    at = z+step*centroid;
                    if (pair) {
                        media *= 0.5;
                        let influence = near_t*response.a*mass*min(ratio,1.0-ratio);
                        let contrast = abs(u-v)+abs(front_water.x-back_water.x)*dt;
                        split_source = influence*contrast>0.012*F.weather_step;
                        // A hard shadow can cross a uniform bank. Bound the
                        // possible weight of the weaker half before paying
                        // for a separate light query at both centroids.
                        if (!split_source && influence>0.024 && at*len<8200.0) {
                            let p0 = along_beam(beam,z+step*optical_centre(u));
                            let p1 = along_beam(beam,z+step*(1.0+optical_centre(v)));
                            let variation = abs(exp(-water_tau(p0,false))-exp(-water_tau(p1,false)));
                            split_source = influence*variation>0.006*F.weather_step;
                        }
                    }
                } else {
                    media.x = valley_water(along_beam(beam, at), footprint) * (1.0 - smoothstep(0.74 * limit, limit, at));
                }
                for (var part=0u; part<select(1u,2u,split_source); part++) {
                    let extent = select(dz,step,split_source);
                    if (split_source) {
                        media = select(front_water,back_water,part==1u);
                        at = z+step*(f32(part)+optical_centre((media.x+media.y)*step*len));
                    }
                    let sigma = media.x+media.y;
                    if (sigma<=0.0) { continue; }
                    let p = along_beam(beam, at);
                    var orbital = 0.0;
                    var missing = 0.0;
                    if (F.planet != 0u) {
                        // Switch the entire source together. The horizon and
                        // the local map each cover their own share of sunlight.
                        missing = missing_sun(p);
                        let off_map = smoothstep(0.0, 0.8, missing) * smoothstep(3000.0, 6200.0, at * len);
                        orbital = max(smoothstep(13500.0, 27000.0, at * len), off_map);
                    }
                    var source = vec3f(0.0);
                    if (orbital < 1.0) {
                        var tau = water_tau(p, false);
                        if (F.planet == 0u) { tau = valley_contact(p, at * len, tau); }
                        else { tau = extend_sun(p, tau, missing); }
                        let above = water_tau(p, true);
                        var visible = 1.0;
                        if (at < 6500.0 && p.y < 2100.0) {
                            visible = mix(lit_fraction(ray * at, ray * extent), 1.0, smoothstep(4400.0, 6500.0, at));
                        }
                        source = scatter_light(on_ray(day,ray), vec4f(sigma, visible, tau, above), p);
                    }
                    if (orbital > 0.0) {
                        let point = ray * at - F.middle;
                        let distant = horizon_source(point,p.y*0.001,normalize(point),view,phase,media,
                                                     vec2f(F.cloud_density,F.fog_density),footprint,0.0,climate_at_start,band);
                        source = mix(source, distant, orbital);
                    }
                    let old = response.a;
                    response = add_segment(response,sigma*extent*len,droplet(source,uv,air_at,at*len*0.001));
                    moment += (old-response.a)*at;
                    if (response.a*near_t<=0.002) { break; }
                }
                if (z<hit) { surface_light = response; surface_moment = moment; }
                if (response.a*near_t<=0.002) { break; }
                z += dz;
            }
            let depth = moment / max(1.0 - response.a, 0.0001);
            out_ = reproject(ray, depth, edge, response, f32(size.z), false);
        }
        textureStore(result, vec3u(id.xy, i), out_);
    }
    let depth = surface_moment / max(1.0 - surface_light.a, 0.0001);
    let here = reproject(ray, depth, hit, surface_light, f32(size.z), true);
    textureStore(result, vec3u(id.xy, FAR_KNOTS), here);
    textureStore(result, vec3u(id.xy, FAR_KNOTS + 1u), vec4f(hit, 0.0, 0.0, 0.0));
}
