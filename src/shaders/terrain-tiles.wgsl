// A physical slot can hold only one virtual tile at a time. Tags and
// moduli match terrain-data.ts. Both geometry and its build gate read them.
struct TerrainTable { tags: array<vec4u,141> }
@group(0) @binding(12) var<uniform> terrain_table: TerrainTable;
struct Window { first: i32, width: i32, start: i32, columns: i32, rows: i32 }
fn global_window(fine: bool) -> Window {
    if (fine) { return Window(4096,360,100,15,12); }
    return Window(0,90,0,10,10);
}
fn local_window(mip: u32) -> Window {
    switch mip {
        case 0u: { return Window(69120,30,280,10,10); }
        case 1u: { return Window(70020,15,380,10,10); }
        case 2u: { return Window(70245,8,480,8,8); }
        case 3u: { return Window(70309,4,544,4,4); }
        default: { return Window(70325,2,560,2,2); }
    }
}
fn tile_slot(w: Window, tile: vec2i) -> i32 {
    return w.start + (tile.y % w.rows)*w.columns + tile.x % w.columns;
}
fn tile_tag(w: Window, tile: vec2i, slot: i32) -> u32 {
    let actual = terrain_table.tags[slot/4][slot%4];
    let wanted = u32(w.first + tile.y*w.width + tile.x + 1);
    return select(0u,actual,(actual&0x3fffffffu)==wanted);
}
