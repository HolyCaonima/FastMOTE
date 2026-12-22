//! Make a separate verification entry. No counter runs on a timed frame.
//! The counters refer to shader calls, before texture filtering or caches.
pub fn instrument(text: String) -> String {
    let mut result = text.replace("fn main(", "fn costs(")
        .replace("textureLoad(", "read_voxel(")
        .replace("textureSampleLevel(", "sample_volume(");
    for image in ["through", "many", "climate"] {
        result = result.replace(&format!("sample_volume({image},"), &format!("sample_plane({image},"));
    }
    for (function, component) in [("globe_interval", "z"), ("integrate_particle", "w")] {
        let signature = result.find(&format!("fn {function}(")).unwrap();
        let start = signature + result[signature..].find('{').unwrap() + 1;
        result.insert_str(start, &format!(" work.{component}++;"));
    }
    let end = result.rfind('}').unwrap();
    result.insert_str(end, " usage_[id.x] = work;");
    result += include_str!("counts.wgsl");
    result
}
