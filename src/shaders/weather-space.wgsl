// WHY: one coordinate system for the camera, the sun and the surface receivers.
// Only the valley repeats at the periods below. On the globe SKY_PERIOD is
// the width of the local light cache, independent of the density field.
const SKY_PERIOD = 16384.0;
const MIST_PERIOD = 4096.0;
const WEATHER_RANGE = 28672.0;
const SHAFT_LENGTH = 12.0; // kilometres

fn weather_vector(rel: vec3f) -> vec3f {
    return vec3f(dot(F.weather_east, rel), dot(normalize(-F.middle), rel), dot(F.weather_north, rel));
}
fn weather_point(rel: vec3f) -> vec3f {
    let p = weather_vector(rel);
    return F.fog_origin + p + vec3f(0.0, dot(p.xz, p.xz) / 12742000.0, 0.0);
}
fn along_beam(beam: vec3f, t: f32) -> vec3f {
    return F.fog_origin + beam * t + vec3f(0.0, dot(beam.xz, beam.xz) * t * t / 12742000.0, 0.0);
}
fn weather_on() -> bool {
    return F.fog_density + F.cloud_density + F.plume > 0.0 &&
           (F.planet == 0u || F.fog_origin.y < F.land_limit + WEATHER_RANGE);
}
fn weather_rate(cloud: bool) -> f32 { return select(F.fog_density + select(F.plume, 0.0, F.planet != 0u), F.cloud_density, cloud); }
fn nominal_span(cloud: bool) -> vec2f {
    return select(vec2f(F.fog_top - F.fog_depth, F.fog_depth), vec2f(F.cloud_base, F.cloud_depth), cloud);
}
fn weather_span(cloud: bool) -> vec2f {
    if (F.planet == 0u) { return nominal_span(cloud); }
    // Conservative altitude bounds. The actual base follows the mountain.
    let low = F.fog_top - F.fog_depth - 2100.0;
    let follow = 1.0 - smoothstep(0.0, 450.0, F.cloud_base);
    let layer = vec2f(F.cloud_base - 2000.0*follow, F.cloud_depth + mix(EARTH_CEILING, 12500.0, follow));
    return select(vec2f(low, F.land_limit - low), layer, cloud);
}
fn light_origin() -> vec2f {
    return select(vec2f(0.0), F.light_offset, F.planet == 1u);
}
fn light_uv(xz: vec2f) -> vec2f {
    return (xz - light_origin()) / SKY_PERIOD + select(0.0, 0.5, F.planet != 0u);
}
fn light_weight(uv: vec2f) -> f32 {
    if (F.planet == 0u) { return 1.0; }
    let d = abs(uv - 0.5);
    return 1.0 - smoothstep(0.39, 0.49, max(d.x, d.y));
}
// Keep the resolution of the optical cache as a deck approaches the ground.
fn column_span(cloud: bool, land: f32) -> vec2f {
    if (F.planet == 0u) { return nominal_span(cloud); }
    let follow = select(1.0, 1.0 - smoothstep(0.0, 450.0, F.cloud_base), cloud);
    return nominal_span(cloud) + vec2f(land * follow, EARTH_CEILING * (1.0 - follow));
}
// The deep map partitions height by a mixture of uniform measure over
// its entire support and uniform measure inside the local cloud deck.
// No tail is discarded. Parameters are base, span, relative deck origin
// and the fraction of knots allocated to the deck alone.
fn light_domain(cloud: bool, land: f32, datum: f32) -> vec4f {
    let range_ = column_span(cloud,land);
    let elevated = cloud && F.planet!=0u;
    let follow = select(0.0,smoothstep(0.0,450.0,F.cloud_base),elevated);
    return vec4f(range_,follow*datum/range_.y,0.65*follow);
}

fn light_index(y: f32, domain: vec4f) -> f32 {
    let u = saturate((y-domain.z)*domain.y/F.cloud_depth);
    return mix(y,u,domain.w);
}

// Inverse CDF. The only moving boundaries are the two deck faces.
fn light_height(t: f32, domain: vec4f) -> f32 {
    let uniform_ = 1.0-domain.w;
    let length_ = uniform_*F.cloud_depth/domain.y+domain.w;
    let u = saturate((t-uniform_*domain.z)/length_);
    return (t-domain.w*u)/uniform_;
}

fn light_pivot(domain: vec4f) -> f32 {
    let focus = domain.z*domain.y+0.5*F.cloud_depth;
    return domain.x+mix(0.5*domain.y,focus,domain.w/0.65);
}

// Every column shares one datum so that the sheared rays stay parallel.
// Keep it in the same metadata plane as the ground under each column.
fn light_span(map: texture_3d<f32>, p: vec3f, cloud: bool, linear_: sampler) -> vec4f {
    if (F.planet==0u) { return vec4f(nominal_span(cloud),0.0,0.0); }
    let depth = textureDimensions(map).z;
    if (cloud && F.cloud_base>=450.0) {
        let datum = textureLoad(map,vec3u(0u,0u,depth-1u),0).g;
        return light_domain(true,0.0,datum);
    }
    let size = f32(depth);
    let data = textureSampleLevel(map,linear_,vec3f(light_uv(p.xz),1.0-0.5/size),0.0);
    return light_domain(cloud,data.r,data.g);
}
fn sun_slope() -> vec2f {
    // Keep the shadow finite as the sun crosses the horizon.
    return F.weather_sun.xz / max(0.105, F.weather_sun.y);
}

fn plume_centre() -> vec3f {
    return F.smoke_site+(0.5-SMOKE_ORIGIN)*SMOKE_SIZE;
}
fn solar_basis() -> mat3x3f {
    let z = F.weather_sun;
    // Rotate the tangent basis from zenith. No flip as the sun passes overhead.
    let k = 1.0/max(0.001,1.0+z.y);
    let x = vec3f(1.0-k*z.x*z.x,-z.x,-k*z.x*z.z);
    return mat3x3f(x,cross(z,x),z);
}

// Tight orthographic support with a filter guard for every orientation.
fn plume_extent(basis: mat3x3f) -> vec3f {
    let rows = transpose(basis);
    let extent = abs(rows[0])+abs(rows[1])+abs(rows[2]);
    return (SMOKE_SIZE*1.02)*extent;
}

fn smoke_window() -> vec2f {
    let axis = weather_vector(F.ahead);
    let centre = dot(axis,plume_centre());
    let extent = dot(abs(axis),vec3f(0.5*SMOKE_SIZE));
    let lo = max(0.0,centre-extent);
    return vec2f(lo,max(0.001,centre+extent-lo));
}
