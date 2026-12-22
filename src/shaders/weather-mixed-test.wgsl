//! uses light air sky optical-profile weather-space weather-page-grid weather-dictionary weather-detail weather-pages weather-cube weather-virtual weather-globe weather-local weather-shadow optical-phase optical-incident optical-probe optical-puff
// Independent uniform integration in the overlap patch. Sample the
// generator and every soot vertex directly. Only the incident fields
// and material definitions are shared with the adaptive integrator.
@group(0) @binding(0) var<uniform> F: Frame;
@group(0) @binding(1) var grain: texture_3d<f32>;
@group(0) @binding(2) var repeat_: sampler;
@group(0) @binding(3) var world: texture_3d<f32>;
@group(0) @binding(4) var climate: texture_2d<f32>;
@group(0) @binding(5) var<uniform> page_table: array<vec4i,PAGE_SLOTS>;
@group(0) @binding(9) var soot_field: texture_3d<f32>;
@group(0) @binding(11) var opacity: texture_3d<f32>;
@group(0) @binding(12) var through: texture_2d<f32>;
@group(0) @binding(13) var many: texture_2d<f32>;
@group(0) @binding(14) var level_: sampler;
@group(0) @binding(17) var incident_light: texture_3d<f32>;
@group(0) @binding(15) var<storage,read> lines: array<vec4f>;
@group(0) @binding(16) var<storage,read_write> results: array<vec4f>;

@compute @workgroup_size(32)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let index = 3u*id.x;
    let a = lines[index];
    let b = lines[index+1u];
    let radius = lines[index+2u].xy;
    let d = normalize(b.xyz);
    let nu = clamp(dot(d,F.sun),-1.0,1.0);
    let n = f32(textureDimensions(soot_field).x-1u);
    let count = select(2048u,8192u,id.y==1u);
    let ds = (b.w-a.w)/f32(count);
    var depth = vec3f(0.0);
    var energy = vec3f(0.0);
    for (var block=0u; block<count; block+=32u) {
        var sum = vec3f(0.0);
        var light = vec3f(0.0);
        for (var i=0u; i<32u; i++) {
            let t = a.w+ds*(f32(block+i)+0.5);
            let rel = a.xyz+d*t;
            let p = weather_point(rel);
            let high = p.y*0.001;
            let mu = dot(normalize(rel-F.middle),F.sun);
            let air = air_coefficients(exp(-high/8.0),exp(-high/1.2),ozone_at(high));
            let banks = planet_media(p,radius.x+radius.y*t);
            let water = banks.x+banks.y;
            let local = weather_vector(rel)-F.smoke_site;
            let uvw = SMOKE_ORIGIN+local/SMOKE_SIZE;
            var soot = 0.0;
            if (all(uvw>=vec3f(0.0)) && all(uvw<vec3f(1.0))) {
                soot = F.plume*(sample_offset(soot_field,n*uvw,vec3u(0)).x+puff_at(local));
            }
            // Local test rays stay within the fully resident solar map.
            let sun = SUN_POWER*sun_through(high,mu)*exp(-water_tau(p,false)-plume_tau(rel));
            let sky = mix(SUN_POWER*many_at(high,mu)+NIGHT,incident_mean(incident_light,level_,uvw),
                          incident_weight(incident_light,uvw));
            let gas = air.gas*(sky+sun*gas_phase(nu));
            let dust = air.dust*(sky+sun*dust_phase(nu));
            let drops = water*(sky+sun*water_phase(nu));
            let particles = soot*CARBON_ALBEDO*(sky+sun*hg(nu,F.smoke_g));
            let tau = ds*(0.001*air.lost+water+soot);
            let density = 0.001*(gas+dust)+drops+particles;
            light += ds*density*exp(-sum-0.5*tau);
            sum += tau;
        }
        energy += exp(-depth)*light;
        depth += sum;
    }
    let row = 4u*id.x+2u*id.y;
    results[row] = vec4f(exp(-depth),0.0);
    results[row+1u] = vec4f(energy,0.0);
}
