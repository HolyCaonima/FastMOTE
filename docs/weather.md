# Unified weather in FastMOTE

The primary application is `FastMOTE.exe` on Windows. See the [README](../README.md) for the build
and keys. **F1** jumps to the high-altitude transition. **3** flies through it from orbit. **F5** jumps
to the landing site and **2** places smoke roughly 3.25 m ahead. **Z** lowers the cloud. **E** freezes
simulation so lateral movement can expose sliding, an abrupt change of lighting or a misplaced plume.

## Native Vulkan application

[Win32](../native/main.cpp) owns the message loop and native menus. The [C++ renderer](../native/gpu.hpp)
selects a Vulkan 1.3 graphics, compute and presentation queue. It owns device memory, dynamic rendering,
compute and graphics pipelines, descriptor sets, barriers, a FIFO swapchain and two frame slots. Each
slot retains its resources until its fence signals. Normal display writes directly to the swapchain.
The CPU reads small terrain and collision probes. Full image readback is confined to checks and recording.

[The offline compiler](../native/shaders/src/main.rs) uses Naga and reflects the descriptor bindings
for each entry point. The two splat programs pack reciprocal depth and the splat index into a Vulkan
64-bit unsigned atomic maximum. The manifest fixes terrain storage at `roomOf(1)`. A runtime guard rejects
other sizes. The [embedded graph](../native/graph.js) translates the shared TypeScript pass descriptions
to Vulkan commands through QuickJS-NG. Vite bundles the graph at build time. The native app contains
no browser engine, HTTP transport, online shader translation or JavaScript server.

## Valley comparison

Try [the 22-second descent](http://localhost:5200/?scene=fog&preset=passage&tour=descent&quality=ultra&hud=0)
or [the moving valley](http://localhost:5200/?scene=fog&quality=ultra). **G** starts a glide from above the
deck. **Z** moves the deck itself down into the mist and back. **L** starts or stops a 72-second cycle
through cumulus, an overcast front, a settled cloud, valley banks and clearing skies. **E** freezes the
weather. **Q** toggles temporal reconstruction. In the valley **U** shows raw transmittance before
tone mapping. Choose **River smoke** for a wind-driven plume. The cloud, fog and smoke sliders act
independently. All heights are in metres relative to the local datum. Wind is in metres per second.

## What the footage suggested

The PC trailer on the [Assassin’s Creed Shadows store page](https://store.steampowered.com/app/3159330/Assassins_Creed_Shadows/)
at 01:02–01:10 shows distinctly readable foreground foliage, mist between wooded ridges, directional
light and a river carrying the changing sky. The Gameplay Showcase on the
[Star Wars Outlaws store page](https://store.steampowered.com/app/2842040/Star_Wars_Outlaws/) at
04:34–04:52 gives a useful test for losing and regaining the horizon during a descent. The overview at
00:50–00:57 also shows a local plume in an open landscape. These are visual references. No footage,
textures, geometry or code from the games is part of the renderer.

Ubisoft describes the interaction of wind, cloud cover and surface water in its
[Shadows technology Q&A](https://www.ubisoft.com/en-gb/game/assassins-creed/news/4XbPPtFyQEtIMWrA9xVDmZ/assassins-creed-shadows-tech-qa)
and [Inside Anvil](https://www.ubisoft.com/en-us/game/assassins-creed/news/3aw71nNlR7kZJzoCATuNtm/inside-anvil-the-technology-powering-assassins-creed-shadows).
[Guerrilla’s Nubis³](https://www.guerrilla-games.com/read/nubis-cubed) is another reference for flying through
a dense cloud. The engineering choices below and all measurements refer only to FastMOTE.

## Planetary state

[The weather controller](../src/gpu/fog.ts) keeps a fixed wind frame and accumulates angular displacement
in double precision. The short-period fields receive camera-relative metre residuals. The landing elevation
only positions the camera. [The global simulation](../src/shaders/weather-world.wgsl) stores vapour,
condensate, temperature and coarse elevation on six 384² cube faces at every quality level. Each step backtraces
in 3D across face boundaries. The model includes solar heating, MOTE aridity and elevation, upslope cooling,
latitude-dependent jets and four parameterized rotating systems. The synoptic clock runs at 64× real time.
Wind and local eddies move in metres and seconds. The global field updates at approximately 8 Hz.

[One density function](../src/shaders/weather-globe.wgsl) defines orbital, local, shadow and reference
samples. The outer pass filters out small features according to the footprint. The near field reintroduces
them using the same position on the sphere. [A streamed SDF pass](../src/shaders/weather-relief.wgsl)
samples the current MOTE bricks in 128² caches spanning 24.576 km and 1.024 km. Fog follows this terrain.
Clouds follow regional relief and transition onto the same terrain as fog in the last 450 m of base height.
The solver approximates one dominant surface with six bounded Newton steps. Opaque depth still clips
arches and foreground objects. Tilted or overhanging surfaces can disagree with the cached height.

[Local smoke](../src/shaders/weather-smoke.wgsl) uses a 6 m cube of 48³, 64³ or 96³ cells, a separate
8 m ground patch, midpoint velocity backtracing, buoyancy, wind, turbulent forcing, density sharpening,
divergence, six or ten Jacobi iterations and a projection step. Advection and projection run only while
the emitter is close and active. At 50–85 m its contribution fades. The column scan intersects the
emitter volume, samples its contents and self-shadow, combines extinction with water, and weights the
scattering albedo by the smoke fraction. One source is supported. Placing another resets the patch.

## Valley state

The [climate pass](../src/shaders/weather-climate.wgsl) updates a 512² sheet roughly eight times per second.
The RGBA channels hold vapour, condensate, updraft and surface moisture. The sheet moves with the prevailing
wind. Semi-Lagrangian advection accounts for residual flow. Local phase change preserves the sum of vapour
and condensate, while forcing relaxes it towards a humidity target. A valley elevation texture drives
upslope cooling and a lowland moisture source. This sheet is allocated only for the valley.

[Density](../src/shaders/weather-density.wgsl) samples a 128³ field of gradient and cellular noise with seven
mip levels. Humidity, lift, convection and shear modulate condensation height, cloud tops, erosion and
small boundary wisps. The main pattern repeats at 16.384 km. The pool has a 4.096 km detail period and
shares the larger humidity field. Optional pale smoke uses an analytic rising cross section anchored to
a source, with wind-advected eddies. It shares the low layer’s height support and optical properties.

## One optical path

At a point **p**, σₜ is the sum of the active extinction coefficients. For a segment of length Δs the
remaining fraction is **t = exp(−σₜ Δs)**. With incident source S, the running radiance L and
transmittance T become **L + T (1 − t) S** and **T t**. Two intervals compose as
**(L₀ + T₀ L₁, T₀ T₁)** in linear HDR. A point on a tree, the ground, a splat or the sky ends the same integral.

## GPU work

1. [Deep light](../src/shaders/weather-light-map.wgsl) integrates sunlight and vertical sky optical depths
   separately for the high and low banks. A sheared projection lets the maps translate with the wind.
   Long oblique sun segments get up to five taps. A change in humidity state, sun, shear or accumulated
   material parameters rebuilds the cache. [Diffuse transport](../src/shaders/weather-diffuse.wgsl)
   filters transmittance from six axial neighbours and eight corners. In Ultra, [local shadow refinement](../src/shaders/weather-contact.wgsl)
   substitutes two detailed samples for the first segment of the sun path near the eye.
2. [Scattering](../src/shaders/weather-scatter.wgsl) uses a two-lobe Henyey–Greenstein phase function,
   three increasingly broad higher-order terms, a density-dependent powder term, sky occlusion and
   approximate ground bounce. [Shadowed air](../src/shaders/weather-shafts.wgsl) estimates the direct
   single scattering removed by terrain and water over the first 12 km. MOTE supplies the solar spectrum,
   sky tables and camera-to-sample aerial perspective. The local weather and the background both account
   for the air in front of them.
3. [Near rasterization](../src/shaders/fog-slices.wgsl) draws 48 instanced strips to an 8 × 6 atlas.
   The vertex shader clips empty rows. On the planet the first 12 slabs cover 0–6 m with 0.5 m spacing.
   The remaining 36 open quadratically out to 1,536 m. The valley uses quadratic spacing throughout. Fragments integrate only
   the occupied portion of a slab, with up to eight density samples on the planet and five in the valley depending on path length and thickness.
   [A column scan](../src/shaders/fog-scan.wgsl) stores a radiance and transmission prefix at each boundary.
4. [Far integration](../src/shaders/weather-far.wgsl) ray marches at reduced resolution out to 28.672 km.
   It skips empty intervals, limits both world and vertical step sizes, splits at the opaque surface and
   layer crossings, and terminates below 0.2% remaining transmission. [Depth reduction](../src/shaders/weather-depth.wgsl)
   uses the valley depth or the nearer of the planet’s winning splat and solid hull.
   [Reconstruction](../src/shaders/fog-view.wgsl)
   uses 16 depth knots plus a separate endpoint integral and its depth. It weights four neighbouring
   endpoints by slope agreement and falls back to the regular knots across silhouettes.
5. Far history follows the extinction-weighted distance, camera step, wind and estimated vertical layer
   motion. It rejects camera cuts, abrupt changes of weather, incompatible surface depths and offscreen
   samples. The [valley](../src/valley.ts) reuses MOTE’s subpixel jitter, temporal resolve and sharpening
   for moving scenes. Frozen and diagnostic views have deterministic sampling. Screen-space reflections
   use the integrated HDR scene, attenuated according to local transmission. The forest uses procedural
   cutouts in both camera and sun passes. Only the valley has this forest and reflective river.
6. [Orbital integration](../src/shaders/weather-orbit.wgsl) begins exactly 28.672 km down the ray.
   Its upper and lower sphere intersections and the actual opaque depth limit the visible path. Each
   interval clips separately to mist and cloud altitude support. The shader composes premultiplied
   radiance and transmission from nonoverlapping intervals. It uses MOTE aerial perspective, solar
   transmittance, a simplified directional scattering model and filtered cloud shadows. Near the join,
   smaller steps and the local erosion kernel reduce changes in apparent coverage. Beyond the local
   light cache a short secondary ray estimates missing solar attenuation. The local integrator blends
   its incident light towards [the same distant source](../src/shaders/weather-horizon.wgsl) between
   13.5 and 27 km. This closes a circular brightness seam without adding a second copy of the cloud.

## Planet validation

Run `npm run check:planet` with the Vulkan SDK validation layer. The [probes](../native/verify.js)
read back the same resources used by the live passes. In Balanced, 4,096 fixed cloud probes gave
identical global densities from orbit and at eye height. Relative L1 error from reconstructing
the same samples with the tangent frame was 0.47%. Shifting by the old 16,384 m repeat distance
changed the normalized L1 sum by 1.07. All 12 cube edges were sampled before and after advection.
The largest normalized difference was 0.00218. The central terrain cache returned 1,332 m against
1,332.71 m from the landing survey. A separate test lowered the cloud with fog disabled, measured
extinction within six metres and lifted it again. Frozen smoke retained its mass and transmission
when the camera left the patch and returned.

In a fixed projected footprint looking down, the cloud-only mean T varied from 0.7655 to 0.7800 over
11 heights from 28.8 to 40 km. The green-channel HDR radiance divided by the absorbed fraction
changed at most 0.51% between adjacent samples. Transmission alone missed an earlier lighting seam.
The table compares local T against 2 m quadrature out to the nearer of the first surface and 28.672 km.
Each view uses 9,216 samples at 640 × 360, Balanced, with frozen weather, smoke off and display AA off.
The test fails above 0.02 mean absolute error per view. An additional 240-frame test captures seven
views on the real Win32 swapchain and checks for frozen output and Vulkan validation errors.

| Pose | Mean absolute error | p95 |
| --- | ---: | ---: |
| Above | 0.01605 | 0.06816 |
| Inside | 0.00524 | 0.01617 |
| Mist | 0.01641 | 0.07971 |
| Ground | 0.00789 | 0.04514 |

## Planet GPU cost

Run `npm run bench:planet -- balanced` with the interactive app closed. The wrapper checks the peak
GPU load over five probes before and after the capture and discards results above 20% or unavailable
readings. Native Vulkan timestamps measure the command buffer at 1920 × 1080. After 90 warm-up frames
the app advances along the descent in 240 steps of 0.1 s. This excludes CPU work, the presentation
queue, display latency and recording. The benchmark serializes query reads. Frame pacing in interactive
mode can differ. Results from the retired preview should not be used to estimate this build's costs.

The RTX 3080 returned the following whole-frame GPU measurements on the native path.

| Profile | Median | p95 | Peak utilization before / after |
| --- | ---: | ---: | ---: |
| Fast | 9.43 ms | 13.27 ms | 3% / 2% |
| Balanced | 10.52 ms | 14.93 ms | 0% / 0% |
| Ultra | 12.80 ms | 18.87 ms | 0% / 0% |

Ultra exceeds a 16.67 ms GPU budget at p95. These figures cover one flight on one device.

## Valley validation

`npm run check:fog` passed 32 assertions in Chrome, covering separate layers, overlap, sun and
sky response, settling and lifting, smoke, the cycle, freezing, view changes and shader errors.
For 3,994 semi-transparent overlaps, the mean absolute difference between T(mixed) and
T(fog) × T(cloud) was 0.00155. No sample exceeded the single-layer minimum by more than 0.02.

`npm run quality:weather` compares raw T against [a dense independent integrator](../src/shaders/weather-reference.wgsl)
using the same extinction law at 2 m intervals. It checks 20,736 pixel centres on a 960 × 540 canvas
per pose. The mean change between the 4 m and 2 m reference was at most 0.000432. Tests fail on
a mean difference above 0.02. The first three numerical columns below give mean absolute errors on [0, 1].
The last two show the tail for Balanced. The dive is a regression for stripes in a near cloud during descent.

| Pose | Fast | Balanced | Ultra | Balanced p95 | Balanced p99 |
| --- | ---: | ---: | ---: | ---: | ---: |
| home | 0.00807 | 0.00703 | 0.00496 | 0.03670 | 0.11446 |
| above | 0.01452 | 0.01325 | 0.00906 | 0.06347 | 0.13001 |
| inside | 0.00327 | 0.00307 | 0.00254 | 0.00823 | 0.03882 |
| cloud | 0.00786 | 0.00691 | 0.00425 | 0.02538 | 0.04666 |
| landed | 0.00585 | 0.00418 | 0.00317 | 0.01847 | 0.04143 |
| dive | 0.01490 | 0.01134 | 0.00727 | 0.04946 | 0.11812 |

The reference checks transmission only. The sky, lighting and closure for multiple scattering still need
a radiometric reference. The tests also report 8-bit display luma differences against Ultra. All three
profiles share the same basic scattering model.

## Valley GPU cost

Run `npm run bench:weather -- balanced 1920`, substituting `fast` or `ultra` and the desired width.
These measurements used an RTX 3080 at 1920 × 1080. The script refuses to time when the largest of five
idle probes exceeds 20% or is unavailable. Peak GPU load before and after the retained runs was 6% / 11%
for Fast, 3% / 8% for Balanced and 4% / 7% for Ultra. An earlier Ultra run ending at 95% was discarded.
Each view gets 60 warm-up and 120 measured frames at fixed 1/60 s animation steps. Five submissions per
batch keep the card fed independently of display refresh. Browser presentation, CPU time, compilation and
initial resource generation are outside the measurement. The flight, descent and cycle exercise their first
three simulated seconds. The benchmark fixes the sun at 16.62 hours, the starting drift at 900 m and
coverage at 0.54 except in overcast and continuous weather.

| Profile | Near columns | Far columns | Sun map | Weather textures |
| --- | ---: | ---: | ---: | ---: |
| Fast | 160 × 90 | 384 × 216 | 128² × 17 | 51.5 MiB |
| Balanced | 224 × 126 | 480 × 270 | 192² × 25 | 83.8 MiB |
| Ultra | 320 × 180 | 640 × 360 | 256² × 33 | 153.3 MiB |

The texture estimate includes both far histories, shafts, direct and diffuse light, the near atlas and
prefix, climate textures, depth limits and the noise mip chain. Driver padding, scene colour, temporal
resolve buffers, terrain, trees, depth, atmosphere and terrain shadows are additional.

Each pair gives p50 / p95 GPU milliseconds. Dedicated weather passes include climate, light rebuilds,
diffuse transport, shafts, depth, rasterization, scan and far integration. Receiver shading, reflection,
the climate copy, composition, temporal AA and sharpening are included in full-frame measurements.
Subtract the clear frame only from the same camera for an approximate incremental cost.

| View | Fast weather | Balanced weather | Ultra weather | Balanced frame |
| --- | ---: | ---: | ---: | ---: |
| clear | 0.000 / 0.000 | 0.000 / 0.000 | 0.000 / 0.000 | 1.227 / 1.504 |
| valley | 0.438 / 0.706 | 0.658 / 1.221 | 1.350 / 2.252 | 1.972 / 2.532 |
| inside | 0.426 / 0.658 | 0.587 / 0.947 | 1.133 / 1.804 | 1.775 / 2.326 |
| above | 0.822 / 1.150 | 1.147 / 1.720 | 2.741 / 3.552 | 2.457 / 3.088 |
| cloud | 0.361 / 0.591 | 0.522 / 0.897 | 1.080 / 1.806 | 1.684 / 2.304 |
| overcast | 0.369 / 0.602 | 0.577 / 1.010 | 1.011 / 1.790 | 2.079 / 2.683 |
| flight | 0.496 / 0.778 | 0.742 / 1.252 | 1.635 / 2.311 | 2.020 / 2.783 |
| smoke | 0.454 / 0.771 | 0.685 / 1.094 | 1.411 / 2.350 | 2.003 / 2.590 |
| descending | 0.439 / 0.723 | 0.644 / 1.217 | 1.283 / 2.187 | 2.149 / 2.724 |
| cycle | 0.443 / 0.755 | 0.652 / 1.013 | 1.332 / 2.246 | 2.165 / 2.748 |

| Full GPU frame | Valley | Inside | Above | Cloud | Flight |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fast | 1.739 / 2.247 | 1.588 / 2.024 | 1.978 / 2.504 | 1.526 / 1.973 | 1.798 / 2.291 |
| Balanced | 1.972 / 2.532 | 1.775 / 2.326 | 2.457 / 3.088 | 1.684 / 2.304 | 2.020 / 2.783 |
| Ultra | 2.656 / 3.788 | 2.507 / 3.109 | 4.077 / 4.769 | 2.279 / 3.005 | 2.925 / 3.616 |

An additional `npm run bench:weather -- ultra 3840` run used 3840 × 2160 output on the same card.
GPU utilization was 0% before and 2% after. Weather grids stay at their Ultra dimensions. The full
resolution depth reduction, receiver shading, temporal resolve and composition still scale with the canvas.

| 4K Ultra | Weather p50 / p95 ms | Full GPU frame p50 / p95 ms |
| --- | ---: | ---: |
| Clear | 0.000 / 0.000 | 3.938 / 4.427 |
| Valley | 1.410 / 2.162 | 5.699 / 6.377 |
| Inside | 1.149 / 1.957 | 4.865 / 5.922 |
| Above | 3.001 / 3.549 | 6.537 / 7.577 |
| Cloud | 1.142 / 1.903 | 5.102 / 6.116 |
| Overcast | 1.070 / 1.793 | 5.228 / 6.070 |
| Flight | 1.683 / 2.450 | 5.733 / 6.711 |
| Smoke | 1.463 / 2.186 | 5.787 / 6.711 |
| Descending | 1.343 / 1.992 | 5.557 / 6.589 |
| Cycle | 1.393 / 2.080 | 5.638 / 6.571 |

The far pass dominates the view from above, especially in Ultra. Planet timings will differ because
the splat engine streams geometry and maintains multiple shadow charts.

## Reproducing the films

Run `npm run film:planet` after building the native application. The app warms up in orbit,
renders 720 frames along the descent and 180 with smoke at the landing point. It sends raw BGRA
swapchain captures to FFmpeg over a local pipe. The optional browser valley test uses
`npm run film:weather`. Both need FFmpeg with libx264 on PATH and write 1080p video at 30 fps
without audio to `scratch/showcase/`.

## Remaining limits

The global mass and heat model omits resolved 3D pressure, precipitation and combustion. Small detail
uses procedural noise. The local smoke solver has finite boundaries and iteration count. It cannot
follow a plume across the planet. The orbit shader approximates multiple scattering, illumination at
the horizon and thin features. The deep map bounds horizontal travel at low sun angles. Fast motion
and silhouettes can still show residual flicker or blur. The valley retains a periodic weather sheet,
analytic smoke, screen-space reflections and cutout foliage. Long-run motion error, full radiometric
accuracy and cross-engine comparisons at equal hardware and quality remain unmeasured.
