//! Offline build only. The executable consumes SPIR-V and its exact descriptor layouts.
use naga::{back::spv, valid, AddressSpace, ImageClass, TypeInner};
use std::{env, fs, io::Write, path::Path};

mod counts;

const MODULES: &str = "choose gather gather_splits refine refine_splits emit show cut hull splat wide shade
    filter pops feet present sharpen upscale chart-cut chart-splat chart-sun chart-top air-tables haze
    weather-world weather-paint weather-fill weather-relief weather-smoke weather-depth weather-noise weather-light-map weather-branches weather-section
    weather-exchange weather-exchange-test weather-mixed-test weather-trace weather-trace-counts weather-beam weather-bounds weather-sky-test weather-soot weather-probe weather-vt-test weather-integral-test weather-resolved weather-reference weather-shafts weather-diffuse weather-far fog-slices fog-scan";

fn source(name: &str) -> String {
    let read = |s: &str| fs::read_to_string(format!("src/shaders/{s}.wgsl")).unwrap();
    let file = read(name.trim_end_matches("_splits"));
    let mut text = read("common");
    if let Some(deps) = file
        .lines()
        .next()
        .and_then(|l| l.strip_prefix("//! uses "))
    {
        for dep in deps.split_whitespace() {
            if dep == "optical-particle" && env::args().any(|arg| arg == "--march") {
                text += &read("optical-march");
            } else {
                text += &read(dep);
            }
        }
    }
    text += &file;
    // Same store as roomOf(1). Specialise the two split passes separately.
    // Native weather passes are submitted only for a live globe. Remove
    // the flat valley loops here, before inlining the two density laws.
    // Shade also runs with weather off and must keep the runtime flag.
    if matches!(name, "weather-far" | "fog-slices" | "weather-light-map" | "fog-scan" | "weather-shafts") {
        text = text.replace("F.planet", "1u");
    }
    let mut result = String::new();
    if name == "splat" || name == "wide" {
        result.push_str("fn pack_hit(v: vec2u) -> u64 { return (u64(v.y) << 32u) | u64(v.x); }\n");
    }
    for line in text.lines() {
        if let Some(def) = line.strip_prefix("override ") {
            let (key, value) = def.split_once('=').unwrap();
            let value = match key.split_whitespace().next().unwrap() {
                "FAMILIES" | "FIELDS" => "57344u;",
                "CHUNKS" => "983040u;",
                "FOR_SPLITS" if name.ends_with("_splits") => "true;",
                "metadata" => "1u;",
                "stride" => "2.0;",
                _ => value,
            };
            result += &format!("const {key}= {value}\n");
        } else {
            // Vulkan's unsigned 64-bit maximum orders 1/z first, then the splat id.
            let mut l = line.replace("atomic<vec2u>", "atomic<u64>");
            if l.contains("atomicStoreMax(") {
                l = l
                    .replace("atomicStoreMax(", "atomicMax(")
                    .replace("], vec2u(", "], pack_hit(vec2u(")
                    .replace(")));", "))));");
            }
            result += &l;
            result.push('\n');
        }
    }
    result
}
fn compile(name: &str, path: &Path, output: &mut Vec<u8>) -> Result<usize, String> {
    let (name, text) = if name == "weather-trace-counts" {
        ("weather-trace", counts::instrument(source("weather-trace")))
    } else {
        (name, source(name))
    };
    let m = naga::front::wgsl::parse_str(&text).map_err(|e| e.emit_to_string(&text))?;
    let info = valid::Validator::new(valid::ValidationFlags::all(), valid::Capabilities::all())
        .validate(&m)
        .map_err(|e| e.emit_to_string(&text))?;
    let mut opts = spv::Options::default();
    opts.lang_version = (1, 5);
    opts.flags.remove(spv::WriterFlags::DEBUG);
    opts.force_loop_bounding = false;
    opts.use_storage_input_output_16 = false;
    for (i, ep) in m.entry_points.iter().enumerate() {
        let spec = spv::PipelineOptions {
            shader_stage: ep.stage,
            entry_point: ep.name.clone(),
        };
        let words = spv::write_vec(&m, &info, &opts, Some(&spec)).map_err(|e| e.to_string())?;
        let label = format!("{}.{}", name, ep.name);
        let mut inputs = Vec::new();
        for (h, var) in m.global_variables.iter() {
            let Some(bind) = var.binding.as_ref() else {
                continue;
            };
            if name != "choose" && info.get_entry_point(i)[h].is_empty() {
                continue;
            }
            assert_eq!(bind.group, 0);
            // VkDescriptorType values, with separate images and samplers.
            let kind = match var.space {
                AddressSpace::Uniform => 6,
                AddressSpace::Storage { .. } => 7,
                _ => match m.types[var.ty].inner {
                    TypeInner::Sampler { .. } => 0,
                    TypeInner::Image {
                        class: ImageClass::Storage { .. },
                        ..
                    } => 3,
                    TypeInner::Image { .. } => 2,
                    _ => return Err(format!("unknown resource in {label}")),
                },
            };
            inputs.extend([bind.binding, kind]);
        }
        let mut bytes = vec![];
        for w in words {
            bytes.extend(w.to_le_bytes());
        }
        fs::write(path.join(format!("{label}.spv")), &bytes).unwrap();
        // Counted blobs, all offsets are four-byte aligned.
        let padded = (label.len() + 4) & !3;
        for n in [padded, inputs.len() / 2, bytes.len()] {
            output.extend((n as u32).to_le_bytes());
        }
        output.extend(label.bytes());
        output.resize(output.len() + padded - label.len(), 0);
        for b in inputs {
            output.extend(b.to_le_bytes());
        }
        output.write_all(&bytes).unwrap();
    }
    Ok(m.entry_points.len())
}
fn main() {
    let dir = env::args().nth(1).expect("output directory");
    let path = Path::new(&dir);
    fs::create_dir_all(path).unwrap();
    let mut out = Vec::new();
    let mut count = 0;
    let mut failed = 0;
    for name in MODULES.split_whitespace() {
        match compile(name, path, &mut out) {
            Ok(n) => count += n,
            Err(e) => {
                eprintln!("{name}: {e}");
                failed += 1;
            }
        }
    }
    if failed != 0 {
        std::process::exit(1);
    }
    fs::write(path.join("shaders.bin"), out).unwrap();
    println!("Compiled {count} Vulkan shader stages");
}
