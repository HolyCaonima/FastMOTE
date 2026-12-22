// The CPU only predicts the working set. A split still needs its own
// parent and child footprints to be ready. Leave the parent on screen
// until both are present, so a late upload never requires a tree reset.
fn covered(w: Window, lo: vec2f, hi: vec2f, global_map: bool) -> bool {
    let first = vec2i(floor(lo));
    let last = vec2i(floor(hi));
    for (var y=first.y; y<=last.y; y++) {
        for (var x=first.x; x<=last.x; x++) {
            let tile = vec2i(select(x,(x+w.width)%w.width,global_map),y);
            if (tile_tag(w,tile,tile_slot(w,tile))==0u) { return false; }
        }
    }
    return true;
}

fn ready_to_split(at: vec3i, level: u32) -> bool {
    if (level < 6u || level > 14u) { return true; }
    let h = cell_size(level);
    let p = vec3f(corner_of(at,level))*STEP + 8.0*h;
    let angles = earth_angles(p)*57.29577951;
    // The 19 cubed parent stencil reaches 9*sqrt(3) cells. Include
    // interpolation, small coordinate errors and the finer children.
    let span = 18.0*h/max(1.0,length(p))*57.29577951 + 0.00005;
    let extent = vec2f(span/max(0.07,cos(radians(abs(angles.y)+span))),span);
    if (level <= 11u && abs(angles.y)-span < 84.0) {
        let centre = vec2f(180.0+angles.x,90.0-angles.y);
        let lo = max(centre-extent,vec2f(-180.0,6.0));
        let hi = min(centre+extent,vec2f(540.0,173.9999));
        if (level<=8u && !covered(global_window(false),lo/4.0,hi/4.0,true)) { return false; }
        if (level>=8u && !covered(global_window(true),lo,hi,true)) { return false; }
    }
    if (level>=9u) {
        let local = vec2f(angles.x-104.0,36.0-angles.y)*3600.0;
        let half_ = extent*3600.0;
        if (any(abs(local)-half_>vec2f(3504.0))) { return true; }
        let lo = max(local-half_,vec2f(-3504.0))+3600.5;
        let hi = min(local+half_,vec2f(3504.0))+3600.5;
        for (var l=max(10u,level);l<=min(14u,level+1u);l++) {
            let mip = 14u-l;
            let tile = f32(240u<<mip);
            if (!covered(local_window(mip),lo/tile,hi/tile,false)) { return false; }
        }
    }
    return true;
}
