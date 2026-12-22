//! uses light air sky
// Freeze the live coefficients, angular mean and boundary data together.
// Only --verify creates the readback. The CPU reconstructs all optical
// depths from the first two channels without the stored attenuation.
@group(0) @binding(0) var<uniform> F: Frame;
@group(0) @binding(1) var through: texture_2d<f32>;
@group(0) @binding(2) var many: texture_2d<f32>;
@group(0) @binding(3) var whole: texture_2d_array<f32>;
@group(0) @binding(4) var level_: sampler;
@group(0) @binding(5) var mixture: texture_3d<f32>;
@group(0) @binding(6) var field: texture_3d<f32>;
@group(0) @binding(7) var<storage,read_write> samples: array<vec4f>;

@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let n = textureDimensions(mixture).x;
    let i = id.x;
    let p = vec3u(i%n,(i/n)%n,i/(n*n));
    var mean = 0.0;
    for (var j=0u; j<6u; j++) {
        mean += textureLoad(field,p+vec3u(0,0,j*n),0).y;
    }
    samples[i+1u] = vec4f(textureLoad(mixture,p,0).xyz,mean/6.0);
    if (i==0u) {
        let h = max(0.0,F.high+F.smoke_site.y*0.001);
        let mu = F.weather_sun.y;
        let uv = inset(vec2f((mu+0.3)/1.3,sqrt(saturate(h/AIR))),vec2f(128.0,16.0));
        let sun = SUN_POWER.y*sun_through(h,mu).y;
        let sky = max(0.0,textureSampleLevel(whole,level_,uv,0,0.0).y)+NIGHT.y;
        samples[0]=vec4f(sun,sky,mu,SMOKE_SIZE);
    }
}
