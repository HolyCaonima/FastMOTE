// Keep the quadrature oracle independent of paging, interpolation and LOD.
fn air_column(n: vec3f) -> vec4f { return textureSampleLevel(world,repeat_,n,0.0); }
fn band_column(n: vec3f, footprint: f32) -> vec4f {
    return weather_band(n*PAGE_RADIUS-cross(F.world_drift,n),footprint);
}
fn globe_noise(p: vec3f, lod: f32) -> vec4f {
    return textureSampleLevel(grain,repeat_,p,clamp(lod,0.0,6.0));
}
fn linked_air(n: vec3f, page: u32) -> vec4f { return air_column(n); }
