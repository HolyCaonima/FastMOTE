// The sun atlas is sheared, the sky atlas is vertical. A receiver can
// leave either one first. Keep their weights separate until both paths
// have a replacement for every missing sample.
struct DiffuseMap {
    energy : vec2f,
    weight : vec2f,
}
fn indirect_water(p: vec3f, cloud: bool) -> DiffuseMap {
    if (weather_rate(cloud)==0.0) { return DiffuseMap(vec2f(1.0),vec2f(1.0)); }
    let span = light_span(transport, p, cloud, repeat_);
    let y = (p.y - span.x) / span.y;
    let uv = light_uv(p.xz);
    let slant = uv + sun_slope() * ((light_pivot(span)-p.y) / SKY_PERIOD);
    let weight = vec2f(light_weight(slant),light_weight(uv));
    if (y>=1.0 || all(weight==vec2f(0.0))) { return DiffuseMap(vec2f(1.0),weight); }
    let count = f32(textureDimensions(transport).z);
    let h = (light_index(saturate(y),span) * (count - 1.0 - f32(F.planet)) + 0.5) / count;
    let sun = textureSampleLevel(transport, repeat_, vec3f(slant, h), 0.0).xy;
    let sky = textureSampleLevel(transport, repeat_, vec3f(uv, h), 0.0).zw;
    let value = select(vec2f(sun.y, sky.y), vec2f(sun.x, sky.x), cloud);
    return DiffuseMap(value,weight);
}

// Raster samples have already integrated the solar contact interval.
// A grazing ray can leave the map even a few metres from the camera.
fn scatter_light(L: Lighting, m: vec4f, p: vec3f) -> vec3f {
    let cloud = indirect_water(p,true);
    let mist = indirect_water(p,false);
    let outside = column_energy(m.zw,true);
    let energy = mix(outside,cloud.energy,cloud.weight)*mix(vec2f(1.0),mist.energy,mist.weight);
    return water_source(L,p.y,m.x,m.y,WaterLight(m.zw,energy));
}
