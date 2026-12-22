# GPU frame and stage measurements

2026-12-22, Windows x64, RTX 3080 10 GB, driver 591.86, default clock policy.
See [finite transport](optical-transport.md) for the limits of this comparison.
All runs use the landing at 1742.70 m before the separate measured terrain update.
The previous build is `49c30af`. The current column is the optical update with
analytic Q1 smoke integration. March uses the same update with twelve midpoint
samples per cell edge. The two paths differ only where a ray enters smoke.

Each independent run warms up for 90 frames and measures 240. The first timed
frame starts the descent. On the smoke route the emitter starts on frame 45.
The order reverses on even rounds. On the descent route there is no emitter.
One attempt was discarded for a high final load and three further attempts
were blocked before starting. Each retained run passed both idle checks.

| Route and build | 1 | 2 | 3 | 4 | 5 | Median ± MAD |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| smoke prior median | 13.0219 | 13.1564 | 13.1259 | 13.0012 | 13.0778 | 13.0778 ± 0.0559 |
| smoke prior p95 | 17.4814 | 18.0183 | 17.4657 | 17.1865 | 17.4217 | 17.4657 ± 0.0440 |
| smoke current median | 13.5499 | 13.5937 | 13.6459 | 13.6264 | 13.4571 | 13.5937 ± 0.0438 |
| smoke current p95 | 17.5886 | 18.1442 | 18.0088 | 17.5253 | 17.7300 | 17.7300 ± 0.2047 |
| smoke march median | 14.0276 | 14.0196 | 14.1874 | 13.8698 | 13.6229 | 14.0196 ± 0.1498 |
| smoke march p95 | 18.1228 | 18.5302 | 18.6538 | 18.3990 | 17.9302 | 18.3990 ± 0.2548 |
| descent prior median | 12.6424 | 13.0912 | 13.1254 | 12.9784 | 12.5880 | 12.9784 ± 0.1470 |
| descent prior p95 | 17.3412 | 17.4204 | 17.5730 | 17.5915 | 17.2811 | 17.4204 ± 0.1393 |
| descent current median | 13.2443 | 13.4689 | 12.5430 | 12.8166 | 12.7324 | 12.8166 ± 0.2736 |
| descent current p95 | 17.8653 | 17.6308 | 18.1653 | 17.2819 | 18.0003 | 17.8653 ± 0.2345 |

Vulkan 1.3 | NVIDIA GeForce RTX 3080, Balanced, 1920 × 1080. Whole frames in ms. MAD is the median absolute deviation.

Each pass entry gives calls / mean ms per frame / p95 ms per call from a separate diagnostic run.

| Pass | smoke prior | smoke current | smoke march | descent prior | descent current |
| --- | ---: | ---: | ---: | ---: | ---: |
| fog-scan | 240 / 0.521 / 0.726 | 240 / 0.747 / 0.953 | 240 / 0.969 / 1.200 | 175 / 0.054 / 0.269 | 175 / 0.059 / 0.270 |
| fog-slices | 240 / 0.810 / 1.062 | 240 / 0.828 / 1.042 | 240 / 0.833 / 1.087 | 175 / 0.301 / 0.817 | 175 / 0.306 / 0.828 |
| shade | 240 / 2.193 / 2.925 | 240 / 2.231 / 2.985 | 240 / 2.234 / 2.885 | 240 / 3.130 / 5.643 | 240 / 3.201 / 5.586 |
| weather-beam | n/a | 240 / 0.136 / 0.134 | 240 / 0.213 / 0.216 | n/a | n/a |
| weather-bounds | 240 / 0.012 / 0.013 | 240 / 0.013 / 0.013 | 240 / 0.014 / 0.013 | 175 / 0.010 / 0.012 | 175 / 0.010 / 0.013 |
| weather-branches | 240 / 0.078 / 0.078 | 240 / 0.085 / 0.078 | 240 / 0.088 / 0.287 | 175 / 0.047 / 0.078 | 175 / 0.051 / 0.078 |
| weather-depth | 240 / 0.040 / 0.039 | 240 / 0.039 / 0.039 | 240 / 0.041 / 0.040 | 175 / 0.033 / 0.052 | 175 / 0.030 / 0.048 |
| weather-diffuse | 60 / 0.007 / 0.030 | 60 / 0.007 / 0.031 | 60 / 0.007 / 0.031 | 101 / 0.012 / 0.031 | 101 / 0.012 / 0.031 |
| weather-exchange | n/a | 720 / 0.059 / 0.031 | 720 / 0.055 / 0.032 | n/a | n/a |
| weather-far | 240 / 3.085 / 3.285 | 240 / 3.098 / 3.397 | 240 / 3.136 / 3.646 | 175 / 1.832 / 3.768 | 175 / 1.841 / 3.816 |
| weather-fill | 300 / 0.029 / 0.068 | 300 / 0.032 / 0.068 | 300 / 0.033 / 0.069 | 360 / 0.056 / 0.070 | 360 / 0.055 / 0.071 |
| weather-light-map | 60 / 0.185 / 0.936 | 60 / 0.194 / 0.953 | 60 / 0.198 / 0.966 | 101 / 0.269 / 0.816 | 101 / 0.279 / 0.830 |
| weather-relief | 240 / 0.141 / 0.142 | 240 / 0.140 / 0.141 | 240 / 0.144 / 0.143 | 175 / 0.080 / 0.139 | 175 / 0.082 / 0.139 |
| weather-shafts | 240 / 0.179 / 0.378 | 240 / 0.181 / 0.380 | 240 / 0.175 / 0.170 | 175 / 0.115 / 0.177 | 175 / 0.122 / 0.339 |
| weather-smoke | 2160 / 0.151 / 0.041 | 2160 / 0.149 / 0.043 | 2160 / 0.140 / 0.042 | n/a | n/a |
| weather-soot | 240 / 0.067 / 0.081 | 240 / 0.056 / 0.066 | 240 / 0.057 / 0.065 | n/a | n/a |
| weather-world | 60 / 0.023 / 0.091 | 60 / 0.023 / 0.091 | 60 / 0.024 / 0.091 | 120 / 0.052 / 0.292 | 120 / 0.045 / 0.092 |

The measurements cover the two normal renderer routes. Finite batch
verification, path tracing and the texture counters ran separately.
The separate measured terrain series follows below.

## Measured terrain at 1553.43 m

The second comparison keeps the embedded survey and flight path in all three
executables. It uses the same device, resolution, warm-up, routes and idle
checks as above. The previous optics are those of `49c30af` with the same
measured terrain as the candidate. The current and march builds differ
only in the smoke cell integral. For this series the report script checks each retained result
against its 240 original GPU timestamps.

This is the embedded 72 by 89 km survey, before the later switch to
disk paging. The disk shards in the current tree are different. The
original files and the matched executable are retained locally under
`scratch/transport/survey-prior/`. These results cannot be assigned to
the streaming build.

To reproduce the previous optics on this terrain, unpack
`git archive 49c30af` into a fresh directory and copy these files from the embedded survey snapshot.
All paths below are relative to their project root.

* `src/world/flight.ts`, `src/world/ground.ts`, `src/gpu/terrain.ts` and
  `src/gpu/terrain-data.ts`
* `src/shaders/` files `survey`, `field`, `check-exact`, `emit`, `feet`,
  `gather` and `refine` with their `.wgsl` extension
* `public/terrain-v1-*.bin` and `public/terrain-data.txt`
* `native/` files `CMakeLists.txt`, `assets.rc`, `graph.js`, `script.hpp`,
  `terrain.hpp`, `terrain-reference.csv`, `verify-terrain.js` and `planet.js`.
  Leave the puff toggle and the `showPuffs` reset out of `planet.js`.
  Keep the original `main.cpp`, optical code and shader compiler.

Build that copy with its own `native/build.ps1`. For this measurement only
the installed Node modules and Rust toolchain paths were redirected to
the existing copies. Run the comparison script in the current project,
passing the three binary paths in the order prior, current, march. The
script writes build hashes, accepted frame logs and a report in its own
scratch directory. If a busy card interrupts the series, repeat the
command with `--resume` and the directory printed at the start. The
three build hashes and the order of all recorded runs must match. Recheck it with `node scripts/report-transport.mjs`
followed by that directory.

The first session retained only the first smoke run before nine attempts
were blocked. The continuation checked the executable hashes and the
existing run order. Six further attempts were blocked at the initial
load check. The 30 retained series passed both idle checks. The frame
series are in `scratch/transport-FTqhfT/`. The benchmark uses the first
device line and the route in each log to check comparability.

| Build | SHA-256 |
| --- | --- |
| prior | `5118e8a282c5d929abe726c033a1ff4850e46a2649c59346e29bde88dd98dea5` |
| current | `7be60fbdf85bd1efc451ce410d8fe3052c8ae14f138c658a51cff3466ff93b17` |
| march | `fe6b319b2a9c1db038d0f313100a2bc252ff95217fee6280fc4f42aefc65a4b4` |

| Route and build | 1 | 2 | 3 | 4 | 5 | Median ± MAD |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| smoke prior median | 12.7856 | 12.0318 | 12.3139 | 12.3620 | 12.3678 | 12.3620 ± 0.0481 |
| smoke prior p95 | 16.6983 | 16.0673 | 16.3887 | 16.0700 | 16.1307 | 16.1307 ± 0.0634 |
| smoke current median | 12.6736 | 12.6932 | 12.7422 | 12.7139 | 12.5756 | 12.6932 ± 0.0207 |
| smoke current p95 | 15.8699 | 16.3561 | 16.3401 | 16.2675 | 16.4629 | 16.3401 ± 0.0726 |
| smoke march median | 12.8159 | 12.9342 | 13.2058 | 13.0981 | 12.9077 | 12.9342 ± 0.1183 |
| smoke march p95 | 16.6284 | 16.9133 | 16.9926 | 16.8509 | 16.8397 | 16.8509 ± 0.0624 |
| descent prior median | 12.4429 | 12.8935 | 12.8963 | 12.9015 | 12.4428 | 12.8935 ± 0.0080 |
| descent prior p95 | 15.6487 | 15.6193 | 16.2588 | 15.8500 | 15.8722 | 15.8500 ± 0.2013 |
| descent current median | 12.7279 | 12.8880 | 12.7904 | 12.8903 | 12.7822 | 12.7904 ± 0.0625 |
| descent current p95 | 16.2952 | 15.9172 | 15.9871 | 16.0775 | 15.8178 | 15.9871 ± 0.0904 |

Vulkan 1.3 | NVIDIA GeForce RTX 3080, Balanced, 1920 × 1080. Whole frames in ms. MAD is the median absolute deviation.

Each pass entry gives calls / mean ms per frame / p95 ms per call from a separate diagnostic run.

| Pass | smoke prior | smoke current | smoke march | descent prior | descent current |
| --- | ---: | ---: | ---: | ---: | ---: |
| fog-scan | 240 / 0.527 / 0.727 | 240 / 0.739 / 0.938 | 240 / 0.940 / 1.169 | 175 / 0.049 / 0.223 | 175 / 0.063 / 0.266 |
| fog-slices | 240 / 0.801 / 1.072 | 240 / 0.816 / 0.822 | 240 / 0.845 / 1.070 | 175 / 0.302 / 0.801 | 175 / 0.311 / 0.820 |
| shade | 240 / 1.973 / 2.390 | 240 / 2.040 / 2.576 | 240 / 2.005 / 2.556 | 240 / 3.131 / 5.507 | 240 / 3.149 / 5.795 |
| weather-beam | n/a | 240 / 0.136 / 0.134 | 240 / 0.216 / 0.413 | n/a | n/a |
| weather-bounds | 240 / 0.013 / 0.013 | 240 / 0.012 / 0.013 | 240 / 0.012 / 0.013 | 175 / 0.010 / 0.013 | 175 / 0.009 / 0.013 |
| weather-branches | 240 / 0.080 / 0.078 | 240 / 0.083 / 0.078 | 240 / 0.079 / 0.078 | 175 / 0.048 / 0.078 | 175 / 0.046 / 0.077 |
| weather-depth | 240 / 0.041 / 0.040 | 240 / 0.039 / 0.040 | 240 / 0.040 / 0.040 | 175 / 0.031 / 0.051 | 175 / 0.032 / 0.051 |
| weather-diffuse | 60 / 0.007 / 0.030 | 60 / 0.007 / 0.031 | 60 / 0.009 / 0.031 | 101 / 0.012 / 0.030 | 101 / 0.013 / 0.031 |
| weather-exchange | n/a | 720 / 0.055 / 0.030 | 720 / 0.052 / 0.030 | n/a | n/a |
| weather-far | 240 / 2.504 / 2.726 | 240 / 2.509 / 2.709 | 240 / 2.557 / 3.064 | 175 / 1.671 / 3.277 | 175 / 1.689 / 3.287 |
| weather-fill | 300 / 0.031 / 0.068 | 300 / 0.029 / 0.068 | 300 / 0.030 / 0.068 | 360 / 0.053 / 0.072 | 360 / 0.053 / 0.072 |
| weather-light-map | 60 / 0.190 / 0.954 | 60 / 0.203 / 0.964 | 60 / 0.204 / 0.962 | 101 / 0.254 / 0.713 | 101 / 0.271 / 0.838 |
| weather-relief | 240 / 0.168 / 0.383 | 240 / 0.161 / 0.381 | 240 / 0.164 / 0.383 | 175 / 0.076 / 0.133 | 175 / 0.081 / 0.140 |
| weather-shafts | 240 / 0.175 / 0.372 | 240 / 0.180 / 0.377 | 240 / 0.173 / 0.169 | 175 / 0.114 / 0.178 | 175 / 0.117 / 0.181 |
| weather-smoke | 2160 / 0.129 / 0.041 | 2160 / 0.130 / 0.043 | 2160 / 0.129 / 0.043 | n/a | n/a |
| weather-soot | 240 / 0.069 / 0.081 | 240 / 0.056 / 0.066 | 240 / 0.059 / 0.066 | n/a | n/a |
| weather-world | 60 / 0.031 / 0.345 | 60 / 0.036 / 0.355 | 60 / 0.037 / 0.355 | 120 / 0.049 / 0.092 | 120 / 0.053 / 0.295 |

Each row covers 24 successive descent frames. Heights are above the landing.
Times are medians of five run medians in ms. Changes are paired within each round.
The last column counts rounds where the new median was lower.

| Height range in m | Prior | Current | Median paired change | Faster rounds |
| --- | ---: | ---: | ---: | ---: |
| 11565074.2 to 3400000 | 5.1887 | 4.7419 | -0.3461 | 4/5 |
| 3130349.7 to 248000 | 9.1063 | 9.0758 | 0.1143 | 2/5 |
| 223139.9 to 21800 | 11.4985 | 12.0268 | 0.6101 | 1/5 |
| 20086.8 to 4700 | 12.7579 | 12.8156 | 0.2304 | 2/5 |
| 4499.1 to 2490 | 12.2278 | 11.4646 | 0.0870 | 2/5 |
| 2427.6 to 1340 | 10.7673 | 11.5966 | 0.3870 | 2/5 |
| 1280.1 to 294 | 13.4185 | 13.9373 | 0.1007 | 1/5 |
| 273.5 to 43 | 14.8042 | 14.6873 | 0.1276 | 2/5 |
| 39.6 to 5.6 | 15.0728 | 15.0632 | -0.1991 | 4/5 |
| 5.2 to 1.7 | 14.5980 | 14.6555 | 0.0705 | 1/5 |

## Paged terrain diagnostics

These use the last build with external terrain shards. No old-optics
result using those shards was collected. The following are individual
instrumented passes. Do not pool their times with the five-round series.
All three were guarded and each recorded 240 frames at 1920 by 1080
Balanced on the same RTX 3080.

| Route | Before / after load in % | Median ms | P95 ms |
| --- | ---: | ---: | ---: |
| Analytic smoke | 4 / 7 | 12.5071 | 17.1290 |
| March smoke | 20 / 4 | 13.6212 | 17.5139 |
| Analytic descent | 4 / 3 | 12.8462 | 16.1579 |

Each entry gives calls / mean ms per frame / p95 ms per call.

| Pass | Analytic smoke | March smoke | Analytic descent |
| --- | ---: | ---: | ---: |
| fog-scan | 240 / 0.733 / 0.934 | 240 / 0.981 / 1.211 | 175 / 0.056 / 0.271 |
| fog-slices | 240 / 0.813 / 0.823 | 240 / 0.851 / 1.093 | 175 / 0.305 / 0.817 |
| shade | 240 / 2.038 / 2.445 | 240 / 2.123 / 2.624 | 240 / 3.083 / 5.388 |
| weather-beam | 240 / 0.140 / 0.340 | 240 / 0.222 / 0.424 | n/a |
| weather-bounds | 240 / 0.013 / 0.013 | 240 / 0.013 / 0.013 | 175 / 0.009 / 0.013 |
| weather-branches | 240 / 0.081 / 0.079 | 240 / 0.081 / 0.079 | 175 / 0.047 / 0.078 |
| weather-depth | 240 / 0.041 / 0.040 | 240 / 0.041 / 0.040 | 175 / 0.033 / 0.052 |
| weather-diffuse | 60 / 0.008 / 0.030 | 60 / 0.008 / 0.032 | 101 / 0.014 / 0.031 |
| weather-exchange | 720 / 0.052 / 0.031 | 720 / 0.053 / 0.030 | n/a |
| weather-far | 240 / 2.503 / 2.694 | 240 / 2.709 / 3.195 | 175 / 1.619 / 3.211 |
| weather-fill | 300 / 0.031 / 0.072 | 300 / 0.030 / 0.067 | 360 / 0.057 / 0.075 |
| weather-light-map | 60 / 0.195 / 0.959 | 60 / 0.208 / 0.980 | 101 / 0.272 / 0.823 |
| weather-relief | 240 / 0.175 / 0.388 | 240 / 0.167 / 0.354 | 175 / 0.075 / 0.131 |
| weather-shafts | 240 / 0.179 / 0.173 | 240 / 0.187 / 0.383 | 175 / 0.117 / 0.180 |
| weather-smoke | 2160 / 0.129 / 0.043 | 2160 / 0.133 / 0.043 | n/a |
| weather-soot | 240 / 0.058 / 0.066 | 240 / 0.054 / 0.063 | n/a |
| weather-world | 60 / 0.031 / 0.349 | 60 / 0.036 / 0.317 | 120 / 0.054 / 0.293 |
