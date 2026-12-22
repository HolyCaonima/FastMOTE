// All live receivers share this lookup, including orbital shading. The
// directory carries the full signed key so reusing a toroidal slot cannot
// turn a missing child into data from another part of the planet.
fn tail_air(n: vec3f) -> vec4f {
    let face = cube_coordinates(n);
    let texel = clamp(face.xy*384.0,vec2f(0.0),vec2f(384.0));
    let block = min(vec2u(texel)>>vec2u(6u),vec2u(5u));
    let tile = block.x+6u*block.y+36u*u32(face.z);
    let at = vec3f(tail_origin(tile))+vec3f(texel-64.0*vec2f(block)+1.0,0.5);
    return textureSampleLevel(world,repeat_,at/vec3f(textureDimensions(world)),0.0);
}
fn resident_page(q: vec3f, rank: u32) -> u32 {
    let key = vec3i(floor(q));
    let slot = page_slot(key,rank);
    let entry = page_table[slot];
    return select(PAGE_NONE,(u32(entry.w)&65535u)-1u,entry.w!=0 && all(entry.xyz==key));
}
// Link a node to the finest available page for the column at its centre.
fn column_page(n: vec3f) -> u32 {
    let p = n*PAGE_RADIUS;
    for (var rank=0u; rank<PAGE_RANKS; rank++) {
        let slot = resident_page(p/page_width(rank),rank);
        if (slot!=PAGE_NONE) { return slot; }
    }
    return PAGE_NONE;
}
fn page_read(q: vec3f, slot: u32, field: bool) -> vec4f {
    let base = page_origin(slot) + vec3u(0u,0u,select(0u,9u,field));
    let at = vec3f(base)+0.5+8.0*fract(q);
    return textureSampleLevel(world,repeat_,at/vec3f(textureDimensions(world)),0.0);
}
fn virtual_column(n: vec3f, footprint: f32, field: bool) -> vec4f {
    // The two channels share a directory. Advect the band between updates
    // without moving the height datum or quantising the wind to eight Hz.
    let p = n*PAGE_RADIUS;
    let at = p-select(vec3f(0.0),cross(F.world_drift-F.page_drift,n),field);
    let delta = abs(at-page_focus());
    let d = max(max(delta.x,delta.y),delta.z);
    var value = vec4f(0.0);
    var weight = 0.0;
    if (d < 3.0*page_width(PAGE_RANKS-1u) && (!field || footprint<2048.0)) {
        var rank = u32(d>=3.0*PAGE_BASE)+u32(d>=6.0*PAGE_BASE)+u32(d>=12.0*PAGE_BASE);
        for (; rank<PAGE_RANKS; rank++) {
            let s = page_width(rank);
            let q = at/s;
            let slot = resident_page(q,rank);
            if (slot==PAGE_NONE) { continue; }
            let v = page_read(q,slot,field);
            if (weight>0.0) { return mix(v,value,weight); }
            weight = 1.0-smoothstep(2.0,3.0,d/s);
            if (weight>=1.0) { return v; }
            value = v;
        }
    }
    var root = vec4f(0.0);
    if (field) { root = weather_band(p-cross(F.world_drift,n),footprint); }
    else { root = tail_air(n); }
    return mix(root,value,weight);
}
fn air_column(n: vec3f) -> vec4f {
    // The inner two page widths have full weight. There is no blend
    // or rank selection on this hot path. Stale keys still fall back.
    let p = n*PAGE_RADIUS;
    let delta = abs(p-page_focus());
    if (all(delta<=vec3f(2.0*PAGE_BASE))) {
        let q = p/PAGE_BASE;
        let id = resident_page(q,0u);
        if (id!=PAGE_NONE) { return page_read(q,id,false); }
    }
    return virtual_column(n,0.0,false);
}
// A ray can exit the centre column before leaving a medium cell.
// Check the directory at the sample before trusting the stored link.
fn linked_air(n: vec3f, page: u32) -> vec4f {
    let p = n*PAGE_RADIUS;
    if (page<256u && all(abs(p-page_focus())<vec3f(2.0*PAGE_BASE))) {
        let q = p/PAGE_BASE;
        if (resident_page(q,0u)==page) { return page_read(q,page,false); }
    }
    return air_column(n);
}
fn band_column(n: vec3f, footprint: f32) -> vec4f {
    // Do not feed a filtered warp back into high-frequency erosion.
    let far = smoothstep(260.0,580.0,footprint)*(1.0-smoothstep(1536.0,2048.0,footprint));
    // Outside every resident window the parent is the procedural
    // band itself. No duplicate evaluation in the two blend regions.
    let q = n*PAGE_RADIUS-cross(F.world_drift-F.page_drift,n);
    if (far==0.0 || any(abs(q-page_focus())>=vec3f(3.0*page_width(PAGE_RANKS-1u)))) {
        return weather_band(n*PAGE_RADIUS-cross(F.world_drift,n),footprint);
    }
    if (far==1.0) { return virtual_column(n,footprint,true); }
    let fine = weather_band(n*PAGE_RADIUS-cross(F.world_drift,n),footprint);
    return mix(fine,virtual_column(n,footprint,true),far);
}
