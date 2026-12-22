//! uses light air sky chart weather-space weather-shadow weather-visibility optical-profile weather-page-grid weather-dictionary weather-detail weather-pages weather-cube weather-virtual weather-globe weather-local optical-puff optical-phase optical-segment
// A world-space discrete ordinate solve in the plume patch. The camera
// never enters the source recurrence. Both materials receive each bounce.
@group(0) @binding(0) var<uniform> F: Frame;
@group(0) @binding(1) var grain: texture_3d<f32>;
@group(0) @binding(2) var repeat_: sampler;
@group(0) @binding(3) var world: texture_3d<f32>;
@group(0) @binding(4) var climate: texture_2d<f32>;
@group(0) @binding(5) var<uniform> page_table: array<vec4i,PAGE_SLOTS>;
@group(0) @binding(6) var soot_field: texture_3d<f32>;
@group(0) @binding(7) var level_: sampler;
@group(0) @binding(8) var opacity: texture_3d<f32>;
@group(0) @binding(9) var<uniform> charts: array<Chart, ON_HAND>;
@group(0) @binding(10) var depths: texture_depth_2d_array;
@group(0) @binding(11) var nearer: sampler_comparison;
@group(0) @binding(18) var many: texture_2d<f32>;
@group(0) @binding(12) var through: texture_2d<f32>;
@group(0) @binding(13) var whole: texture_2d_array<f32>;
@group(0) @binding(14) var compiled_: texture_storage_3d<rgba16float,write>;
@group(0) @binding(15) var material: texture_3d<f32>;
@group(0) @binding(16) var prior: texture_3d<f32>;
@group(0) @binding(17) var next: texture_storage_3d<rgba16float,write>;

// The fourth component holds absorbed mass to the cell centre. A second
// half-cell update gives the outgoing response without another exponential.
@compute @workgroup_size(4,4,4)
fn coefficients(@builtin(global_invocation_id) id: vec3u) {
    let n = f32(textureDimensions(compiled_).x);
    let q = (vec3f(id)+0.5)/n;
    let local = (q-SMOKE_ORIGIN)*SMOKE_SIZE;
    let p = F.smoke_site+local;
    let rel = p.x*F.weather_east-p.y*normalize(F.middle)+p.z*F.weather_north;
    let dim = f32(textureDimensions(soot_field).x);
    let smoke = F.plume*(textureSampleLevel(soot_field,level_,(q*(dim-1.0)+0.5)/dim,0.0).x+puff_at(local));
    let site = weather_point(rel);
    let banks = planet_media(site,0.5*SMOKE_SIZE/n);
    let water = banks.x+banks.y;
    let depth = water+smoke;
    let visibility = lit_fraction(rel,vec3f(0.0))*exp(-water_tau(site,false)-plume_tau(rel));
    textureStore(compiled_,id,vec4f(water,smoke,visibility,opacity_mass(depth*(0.5*SMOKE_SIZE/n))));
}

fn sweep_column(id: vec3u, bounce: bool) {
    let n = textureDimensions(material).x;
    if (any(id.xy>=vec2u(n))) { return; }
    let axis = id.z/2u;
    let reverse = id.z%2u!=0u;
    let high = max(0.0,F.high+F.smoke_site.y*0.001);
    let mu = F.weather_sun.y;
    let at = inset(vec2f((mu+0.3)/1.3,sqrt(saturate(high/AIR))),vec2f(128.0,16.0));
    let sun = SUN_POWER*sun_through(high,mu);
    let sky = max(vec3f(0.0),textureSampleLevel(whole,level_,at,0,0.0).rgb)+NIGHT;
    let floor_ = (sky+sun*max(0.0,mu)/PI)*vec3f(0.16,0.137,0.105);
    var incoming = mix(floor_,sky,select(0.5,f32(reverse),axis==1u));
    for (var i=0u; i<n; i++) {
        let along = select(i,n-1u-i,reverse);
        let p = vec3u(id.xy,along);
        let cell = select(select(p.zxy,p.xzy,axis==1u),p,axis==2u);
        let v = textureLoad(material,cell,0);
        var illumination = sun*(v.z/(4.0*PI));
        if (bounce) {
            var sum = vec3f(0.0);
            for (var j=0u; j<6u; j++) {
                sum += textureLoad(prior,cell+vec3u(0,0,j*n),0).xyz;
            }
            illumination += sum/6.0;
        }
        let albedo = (v.x+CARBON_ALBEDO*v.y)/max(1e-10,v.x+v.y);
        let source = illumination*albedo;
        let centre = mix(incoming,source,v.w);
        textureStore(next,cell+vec3u(0,0,n*id.z),vec4f(centre,1.0));
        incoming = mix(centre,source,v.w);
    }
}
@compute @workgroup_size(8,8)
fn first(@builtin(global_invocation_id) id: vec3u) { sweep_column(id,false); }
@compute @workgroup_size(8,8)
fn second(@builtin(global_invocation_id) id: vec3u) { sweep_column(id,true); }
