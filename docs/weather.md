# Unified weather in FastMOTE

The primary application is `FastMOTE.exe` on Windows. See the [README](../README.md) for the build
and keys. **F1** jumps to the high-altitude transition. **3** flies through it from orbit. **F5** jumps
to the landing site and **2** places smoke roughly 3.25 m ahead. **Z** lowers the cloud. **E** freezes
simulation so lateral movement can expose sliding, an abrupt change of lighting or a misplaced plume.

See [optical integration](optical-live.md) for the first two revisions and
[integration across scales](optical-extent.md) for the current solver, limits and measurements.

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
in 3D across face boundaries. [The Earth seed](earth.md) supplies the relief and annual normals.
The model adds solar heating, upslope cooling, latitude-dependent jets and four rotating systems. The synoptic clock runs at 64× real time.
Wind and local eddies move in metres and seconds. The global field updates at approximately 8 Hz.

[One density function](../src/shaders/weather-globe.wgsl) defines orbital, local, shadow and reference
samples. The outer pass filters out small features according to the footprint. The near field reintroduces
them using the same position on the sphere. [A streamed SDF pass](../src/shaders/weather-relief.wgsl)
samples the current MOTE bricks in 128² caches spanning 24.576 km and 1.024 km. Fog follows this terrain.
Clouds follow regional relief and transition onto the same terrain as fog in the last 450 m of base height.
The solver approximates one dominant surface with six bounded Newton steps. Opaque depth still clips
arches and foreground objects. Tilted or overhanging surfaces can disagree with the cached height.

### Planetary cloud shape

The wind carries a common column for each radial direction. Two fixed sampling
heights, 2,048 m and 2,816 m above sea level, supply lift and regional moisture.
They address the noise, while the actual condensation height follows relief,
humidity and the cloud base control. The 8,192 m texture repeat gives several
kilometre-scale cells per repeat. Lift moves the roof between a shallow sheet
and a convective column. The 4,096 m and 2,048 m repeats form three-dimensional
lobes above that base. The smaller lobes rise with convection and the crown
leans with the wind shear. This is a procedural model of lift.

The 1,024 m and 256 m repeats perturb the edges. The planet's `cloudDetail`
control scales just these two bands. They fade out by footprints of 170 m
and 34 m respectively. From 150 m to 1,100 m the resolved bank blends into
a coverage estimate. The same field drives camera rays, the optical tree,
sunlight and the orbital reference. The separate valley scene keeps its own
density model.

The native check samples 24 heights in each of 64 × 64 columns on 130 m
centres at the landing site, with a 48 m footprint and erosion disabled.
It counts continuous runs above 0.003 m⁻¹, clear columns with optical depth
below 0.01 and the most occupied 9 × 9 neighbourhood. This catches a bank
breaking into shallow fragments. Inspect the silhouette and motion by eye.

[Local smoke](../src/shaders/weather-smoke.wgsl) uses a 6 m cube of 48³, 64³ or 96³ cells, a separate
8 m ground patch, midpoint velocity backtracing, buoyancy, wind, turbulent forcing, density sharpening,
divergence, six or ten Jacobi iterations and a projection step. Advection and projection run only while
the emitter is close and active. At 50–85 m its contribution fades. The column scan intersects the
emitter volume, samples its contents and self-shadow, combines extinction with water, and weights the
scattering albedo by the smoke fraction. One source is supported. Placing another resets the patch.

## Virtual climate and procedural fields

The planet [publishes pages](../src/gpu/weather-pages.ts) before local tree construction
and orbital shading. The climate solver still owns its two 384² × 6 state textures for
advection. The renderer samples a virtual texture. The [dense reference](../src/shaders/weather-direct.wgsl)
retains the original cube and the original periodic noise mip chain for comparison.

* The [pinned mip](../src/shaders/weather-fill.wgsl) holds 216 tiles with 64² interior
  texels each. A one-texel border copies the adjacent tile or face. A cube corner averages
  the three meeting texels. Sampling the border through a second bilinear filter broke
  the seam test.
* Each medium node links to a column at the foot of its centre on the sea sphere.
  The [virtual addresses](../src/shaders/weather-page-grid.wgsl) use the same signed
  Earth-fixed grid as the 4,096 m roots, then double to 8,192, 16,384 and 32,768 m.
  The angular mip covers the rest of the globe. A column shares climate vertically.
  The medium tree resolves the separate heights, densities and smoke.
* Each rank has an 8³ window about the sub-camera point. The GPU rejects boxes outside
  the shell and maps 2,048 logical addresses onto 1,024 physical pairs. Along the dominant
  axis two centres four cells apart cannot both meet the shell. Folding this axis halved
  the brick pool. Every entry records the signed key and physical address. Only a new
  climate step or a changed mapping triggers a refill. This is a software page table
  with a fixed budget. It requires no CPU readback or hardware sparse residency.
* Each physical pair holds two 9³ vertex grids, with common faces generated at identical
  integer coordinates. One stores climate and the other the warped front and band.
  Between climate updates the wind offsets the band alone. The [lookup](../src/shaders/weather-virtual.wgsl)
  blends adjacent ranks over the outer third of their useful radius and tries parents
  on a missing or stale entry. The widest rank fades to global tiles and the periodic
  procedural pages over 65.536 to 98.304 km on the largest projected axis.
* The [procedural dictionary](../src/shaders/weather-detail.wgsl) shares the same eight
  64³ leaf pages across all periods. The eight siblings stay pinned in signed order
  at every mip. Their common corner is at the centre of a repeating 128³ volume.
  Hardware can filter across every page and mip boundary in one sample. The final
  2³ mip has one texel per child. The renderer uses these pages for cloud
  detail, fog, smoke filaments and distant weather. For the band warp, footprints below
  80 m use the dictionary directly. Between 200 and 1,536 m they use cached columns
  where available. Above 2,048 m the dictionary supplies coarser mips. Both joins blend.

The two atlases and directory add 29.42 MiB to the planet. The column atlas takes 20.25 MiB,
the procedural dictionary 9.14 MiB and the directory 32 KiB. These are allocation sizes
before driver padding. The source textures remain allocated. Fine atmospheric state is
reconstructed, so the pages do not provide independent fluid evolution in every octant.

## World-space medium octrees

The [GPU builder](../src/shaders/weather-branches.wgsl) runs after terrain and smoke updates,
before deep lighting and camera integration. It samples all three media on one Earth-fixed cubic
lattice. The [node format](../src/shaders/weather-tree.wgsl) is independent of the terrain SDF.
Each 32-byte record packs the child base and the column page in one word, with 16 bits
for each link. It also holds three support bits per octant,
mean cloud, fog and smoke values, the sampled extinction range, a phase moment, climate and velocity.
Each workgroup reduces eight sets of eight samples without a CPU round trip. The range and means
describe samples. Only support tests may declare empty space.

Each of 15 levels reserves 16³ addresses. Cubes measure 4,096 m at the roots and 0.25 m at the
finest level. The middle 8³ cells can open into the next window. Each child gets a fixed address
relative to that window. [Lookup](../src/shaders/weather-find.wgsl) takes octants from integer
world steps of 1/256 m. A query can also start at a finer resident level without walking from
the root. The coordinates stay anchored when the eye moves. The GPU rebuilds the resident data
each active frame. Allocation is fixed even for pruned regions. There is no persistent global
voxel allocation or separate simulation per node.

The [tree store](../src/gpu/medium-tree.ts) takes 1.875 MiB for 61,440 records,
1.625 MiB for the thirteen shared vertex lattices and 1.875 MiB for residual bounds.
The finest vertex pitch is 12.5 cm. Smoke projection also writes one occupancy bit
per 4³ solver cells. The mask includes the support of the compiled plume. Cloud
height bounds cover the cube-map filter footprint. A cube-face seam uses the full
elevation range. Fog and settled cloud include the extrema of the streamed ground.

The eight centre probes remain useful for display. The [integrator](../src/shaders/optical-water.wgsl)
chooses the parent or the child field using a bound on the decoded vertex residual.
The [near raster pass](../src/shaders/fog-slices.wgsl) tries the continuous field
within 160 m on each world axis, subject to slab width, support and detail limits.
Thin banks retain explicit slab clipping. Deep lighting and contact shadows can use
the same polynomial integrator. The [plume](../src/shaders/weather-soot.wgsl) has
a separate shared vertex lattice anchored to the emitter.

The water phase has a mean cosine of 0.5386. Local smoke uses a separate Henyey–Greenstein
parameter, adjustable in **参数**. The nodes estimate the mixed first angular moment, weighting
smoke by a scalar albedo of 0.46. The scan mixes the two angular responses using the actual
segment composition. The 0.35 smoke default is an artistic choice. The stored smoke sample is
the solver density scaled by emitter strength, before the final filament and edge filters.

**F6** overlays two vertical [sections](../src/shaders/weather-section.wgsl) through the eye.
They show 12 km and 12 m along the horizontal viewing direction. Blue represents cloud, green
fog and orange smoke. The white cross is the eye. The upper section uses the node means. The lower
one samples the compiled plume and integrates a pixel-wide water chord, with the
node mean as a diagnostic fallback.
The overlay disables display upscaling while open. Above local range it shows the global
climate tiles and a 262.144 km map of the regional pages. Cyan marks fine pages and orange
marks coarse ones. The white cross locates the point under the eye.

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
   filters transmittance from six axial neighbours and eight corners. On the planet,
   [local shadow refinement](../src/shaders/optical-contact.wgsl) reuses the receiver density and
   resolves the first interval from the tree when possible. It then takes two further
   samples in Balanced or four in Ultra. The intervals grow towards the sun,
   covering up to 180 m in cloud and 36 m in fog. At low sun the cloud part can grow to
   450 m to resolve a larger fraction of the first projected depth interval without
   adding taps. The cache supplies the remaining optical depth.
   The correction fades from 1,100 to 1,536 m. Fast uses the cache. The valley keeps its own
   two-sample Ultra correction.
2. [Scattering](../src/shaders/weather-lighting.wgsl) is shared by raster slabs, far columns and orbital
   intervals. It uses a two-lobe Henyey–Greenstein phase function,
   three increasingly broad higher-order terms, a density-dependent powder term, sky occlusion and
   approximate ground bounce. [Shadowed air](../src/shaders/weather-shafts.wgsl) estimates the direct
   single scattering removed by terrain and water over the first 12 km. MOTE supplies the solar spectrum,
   sky tables and camera-to-sample aerial perspective. The local weather and the background both account
   for the air in front of them. The [air pass](../src/shaders/haze.wgsl) adds two angular
   layers to each 32-layer volume. Up to 40 km, rays above the geometric horizon can
   reuse the integrated gas, dust, multiple scattering and transmission terms. The
   [view](../src/shaders/sky-view.wgsl) evaluates phase and the solar disc per pixel.
3. [Near rasterization](../src/shaders/fog-slices.wgsl) draws 48 instanced strips to an 8 × 6 atlas.
   The vertex shader clips empty rows. On the planet the first 12 slabs cover 0–6 m with 0.5 m spacing.
   The remaining 36 open quadratically out to 1,536 m. The valley uses quadratic spacing throughout. Fragments integrate only
   the occupied portion of a slab. The procedural fallback has up to eight samples
   on the planet and five in the valley.
   [A column scan](../src/shaders/fog-scan.wgsl) stores a radiance and transmission prefix at each boundary.
4. [Far integration](../src/shaders/weather-far.wgsl) ray marches at reduced resolution out to 28.672 km.
   It skips empty intervals, limits both world and vertical step sizes, splits at the opaque surface and
   layer crossings, and terminates below 0.2% remaining transmission. The planetary relief pass
   bounds the two filtered height charts and the global datum with two unsigned integers. The
   cloud profile also rules out heights before reading noise, while allowing mist at the same point.
   Within a depth knot, two short intervals can share one lighting evaluation. With transmission
   t₁ through the first and T through both, the second sample contributes (t₁ − T) / (1 − T)
   of the absorbed light. Each half has its own optical centroid. The two halves
   can query the source separately when material or direct visibility varies.
   Fast still draws 384 × 216 far columns, using 0.76 times the nominal air
   stride instead of 1.4. The limits on vertical stride and work per knot still apply.
   [Depth reduction](../src/shaders/weather-depth.wgsl)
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
   radiance and transmission from nonoverlapping intervals. Each event gets its own air prefix and
   the sun angle at its local vertical. Smaller steps and the local erosion kernel reduce changes in
   apparent coverage near the join.
   The [sun and sky maps](../src/shaders/weather-scatter.wgsl) have different projections. The far
   integrator fills the missing share of each separately for cloud and mist. Optical depth and diffuse
   energy are blended independently before evaluating scattering. [Short columns](../src/shaders/weather-horizon.wgsl)
   extend up to 600 m overhead and 680 m towards the sun. Each keeps the density at the receiver for
   the first segment and integrates one filtered interval beyond it. The coarsest orbital samples
   use local density alone. When the slanted cloud map runs out close to the eye, the full solar
   trace gives way to the short one between 3 and 6.2 km. From 13.5 to 27 km along the ray both
   map weights fall to zero and the sun angle follows the planet's curvature. This also covers a
   vertical view that stays in the centre of the maps until it reaches the orbital integrator.

### What carried over from studying Unreal Engine

The local UE 5.8.2 shaders `VolumetricCloud.usf` and `VolumetricRenderTarget.usf` informed the
experiments with conservative empty space, growing intervals towards the sun, scattering in shadow
and depth-aware reconstruction. FastMOTE implements these ideas independently. Its rasterised near
slices, shared planetary density, smoke solver and single HDR integral stay in place. No UE source
or assets were imported. There is no matched UE scene or performance result in these measurements.

The following line numbers refer to the local checkout under `Engine/Shaders/Private`.

| UE reference | FastMOTE decision |
| --- | --- |
| `VolumetricCloud.usf` 810–865, conservative density | Derive an altitude bound from the live terrain and the widest possible cloud profile. A cloud rejection leaves the fog test active. |
| `VolumetricCloud.usf` 1064–1110, solar shadow sampling | Concentrate taps near the receiver, then read the remaining path from the existing sheared light cache. |
| `VolumetricCloud.usf` 1359 onwards, scattering orders | Keep FastMOTE's local broad lobes. On resolved cloud tops, attenuate the directional contribution while retaining diffuse light. |
| `VolumetricRenderTarget.usf` 285–299, 467–477 and 977 onwards, history and upsampling | Keep the per-surface endpoint and 16 depth knots. Test moving views and the first frame after a cut against fresh integration. |

At 38 km a half-resolution orbital experiment gave 0.0444 mean absolute transmission error against
full resolution. Recomputing cloud edges reduced it to 0.0046 but increased GPU time. Alternating
columns between frames gave no reliable benefit. Increasing the cloud stride by 85% passed the
static checks but raised a moving view's error from 0.0185 to 0.0270. All three experiments were
removed. Orbital shading still runs at the drawn resolution on every frame.

## Planet validation

Run `npm run check:planet` with the Vulkan SDK validation layer. Add `-- --all` to exercise Fast
and Ultra as well as Balanced. The [probes](../native/verify.js)
read back the same resources used by the live passes. In Balanced, 4,096 fixed cloud probes gave
identical global densities from orbit and at eye height. Relative L1 error from reconstructing
the same samples with the tangent frame was 0.51%. Shifting by the old 16,384 m repeat distance
changed the normalized L1 sum by 1.08. All 12 cube edges and eight corners were sampled before and after advection.
The largest normalized difference was 0.00218. The central terrain cache returned 1,332 m against
1,332.71 m from the landing survey. A separate test lowered the cloud with fog disabled, measured
extinction within six metres and lifted it again. Frozen smoke retained its mass and transmission
when the camera left the patch and returned.

The [spatial test](../src/shaders/weather-probe.wgsl) checks six views at 32,768 points each.
It compares root traversal with direct addressing and tests support against the source fields
before rejection. The earlier floating-point traversal disagreed on 221 cloud points. Integer
addresses removed these mismatches. During the mixed test the host independently checks the
child links of all 61,440 address slots using the double-precision camera position.
In each profile the 196,608 probes found no wrong addresses or missed components above
the test thresholds. Moving the eye with the weather frozen left 3,584 one-metre cells
in common. Re-indexing by absolute world cell on the CPU gave 0.14% relative L1 change in
their mean cloud extinction in all three profiles. This test allows 1% to account for
rounding and changes in the local reconstruction.

The [page tests](../native/verify-pages.js) read 548 live pairs and checked 61,440 links.
Moving the eye by about 8.5 km retained 439 pairs and filled 113. A cut about 400 km away
replaced all 567 pairs at the destination. Returning restored the original addresses. On a
private copy of the directory, shifting each finest key by eight deliberately left the same
toroidal slot with the wrong world key. All 16,384 live probes fell back to the parent.
Clearing every entry selected the pinned mip. Shared faces of 13,636 neighbouring pairs
agreed exactly at the sampled texels. Maximum channel differences against the direct source
were 0.00325 for the noise mip chain, 0.00392 for global tiles and 0.00087 for nearby
climate with height normalised by 2,300 m. The cached band had a worst component difference
of 0.01871 in this neighbourhood. These probes include signed coordinates and fractional LOD.

At the six-metre boundary, 3,359 rays crossed cloud, mist and smoke together. The largest absolute
difference between the combined T and the product of three separate draws was 0.0012786 over the
whole near grid, previously 0.0012835. In Ultra, 7,948 rays overlapped and the worst difference
was 0.0013883. The test fails at 0.002.

At 2,745 receivers in four cloud layers, [a solar probe](../src/shaders/weather-probe.wgsl) integrates
the same density every 2 m towards the sun independently of the deep map. In Balanced the mean
absolute error in direct sunlight transmission fell from 0.12978 to 0.05305. At a solar elevation
of 8.6° the cache alone gave 0.17685 and the corrected result gave 0.13479. Ultra gave 0.04077
and 0.10070 after correction. These probes measure direct transmission. The appearance of multiple
scattering, the cloud tops and the stability of fine shadows still need visual judgement.

In a fixed projected footprint looking down, the cloud-only mean T varied from 0.7640 to 0.7801 over
11 heights from 28.8 to 40 km. The green-channel HDR radiance divided by the absorbed fraction
changed at most 0.47% between adjacent samples. Transmission alone missed an earlier lighting seam.
The table compares local T against 2 m quadrature out to the nearer of the first surface and 28.672 km.
Each view uses 9,216 samples at 640 × 360, Balanced, with smoke and display AA off. The first four
poses freeze the weather. The flight advances wind, translation and turn at 60 Hz for 24 frames,
then cuts into the cloud. The two moving probes sample frames numbered from zero.
The test fails at 0.02 mean absolute error per view. An additional 240-frame test captures nine
views on the real Win32 swapchain and checks for frozen output, both F6 modes and Vulkan
validation errors. The table isolates the virtual texture change against the previous octrees.
Both builds use the original unpaged field for 2 m camera quadrature.

| Pose | Before MAE | Paged MAE | Before p95 | Paged p95 |
| --- | ---: | ---: | ---: | ---: |
| Above | 0.01583 | 0.01594 | 0.06700 | 0.06718 |
| Inside | 0.00518 | 0.00521 | 0.01579 | 0.01577 |
| Mist | 0.01633 | 0.01629 | 0.08024 | 0.07987 |
| Ground | 0.00781 | 0.00783 | 0.04432 | 0.04403 |
| Flight 15 | 0.01829 | 0.01846 | 0.07480 | 0.07537 |
| Flight 23 | 0.01832 | 0.01846 | 0.07312 | 0.07453 |
| First frame after cut | 0.00410 | 0.00417 | 0.01194 | 0.01223 |

Mist improved slightly. The other six mean errors rose. Moving results vary a little
between runs. This is a check against the current frame, with no long-sequence flicker metric.

In Fast the earlier above and mist poses missed the 0.02 target at 0.02020 and 0.02170.
With the shorter stride they measured 0.01637 and 0.01865. An intermediate trial with the
Balanced spacing still reached 0.02061 during flight. Reducing jitter made that worse at
0.02180. The retained spacing gave 0.01975 before paging. Using the cached band at every
footprint reached 0.02136. Restoring detailed warp evaluation on fine pages gave 0.01993
with hardware mip filtering. The remaining margin is narrow.

## Planet GPU cost

Run `npm run bench:planet -- balanced` with the interactive app closed. The wrapper checks the peak
GPU load over five probes before and after the capture and discards results above 20% or unavailable
readings. Native Vulkan timestamps measure the command buffer at 1920 × 1080. After 90 warm-up frames
the app advances along the descent in 240 steps of 0.1 s. This excludes CPU work, the presentation
queue, display latency and recording. The benchmark waits for the current submission fence before
reading the query pool. A query could still return the previous frame until the GPU ran the reset.
This invalidates the old timing series. Interactive display keeps its two frame slots.

For a separate emitter measurement append `--smoke`. Start on the ground, ignite
on frame 45, finish the 90 warm-up frames and measure 240 frames with a simulation
step of 1/30 s each. With `--passes` the wrapper checks that every measured frame
compiled the plume. The descent and stationary views have different terrain costs.

### Virtual texture cost before the optical integrator

These RTX 3080 runs compare the saved local octree executable with the paged build.
Both used the same idle guard and 240-frame descent. Peak load was 0% before and
after all four whole-frame runs. Each configuration has one run. The slowdown is a
measured cost on this route. A repeatable performance gain has yet to be shown.

| Profile | Earlier median ms | Paged median ms | Earlier p95 ms | Paged p95 ms |
| --- | ---: | ---: | ---: | ---: |
| Balanced | 10.28 | 11.15 | 14.40 | 15.41 |
| Ultra | 11.95 | 13.99 | 17.09 | 18.59 |

In the separate Balanced marker runs both peak load pairs were 1% and 0%. Times
include barriers and copies. Means cover all 240 frames. The last two columns count
only active calls. The 360 fill calls cover 120 global refreshes and 240 brick updates.
The route does not exercise an active emitter.

| Pass | Earlier ms/frame | Paged ms/frame | Earlier p95 ms/call | Paged p95 ms/call |
| --- | ---: | ---: | ---: | ---: |
| Page fill | n/a | 0.042 | n/a | 0.051 |
| Local tree | 0.027 | 0.038 | 0.045 | 0.061 |
| Light map | 0.119 | 0.159 | 0.292 | 0.394 |
| Near slices | 0.250 | 0.338 | 0.603 | 0.796 |
| Far | 1.359 | 1.739 | 2.784 | 3.492 |
| Shade including orbit | 2.325 | 2.805 | 3.804 | 5.718 |

Most of the increase appeared in consumers. An earlier paged version filtered every
mip transition in software. Its Balanced far and shade means were 2.044 and 3.070 ms.
Packing three leaf mips and four parent mips for hardware filtering reduced these costs
at the expense of about 3.91 MiB extra storage. Ultra still exceeds 16.67 ms at p95.

### Earlier medium octrees

The baseline here is the lighting build immediately before the tree. Each whole-frame
measurement uses one descent on the RTX 3080 without pass markers. Times are in ms and
each pair of loads gives peak GPU utilisation before and after the run in per cent.

| Profile | Baseline median | Tree median | Baseline p95 | Tree p95 | Baseline, tree loads |
| --- | ---: | ---: | ---: | ---: | --- |
| Balanced | 11.38 | 11.08 | 15.22 | 14.81 | 11/7, 7/8 |
| Ultra | 13.46 | 13.12 | 18.76 | 18.18 | 8/8, 14/7 |

Separate `--passes` runs include barriers and copies between markers. Means use all 240
frames. The p95 uses the 175 active calls, or 100 calls for the light map. Loads were
10/8 and 3/7 for Balanced, 7/6 and 8/3 for Ultra, baseline first.

| Profile and pass | Baseline ms/frame | Tree ms/frame | Baseline p95 ms/call | Tree p95 ms/call |
| --- | ---: | ---: | ---: | ---: |
| Balanced build | n/a | 0.031 | n/a | 0.045 |
| Balanced light map | 0.121 | 0.129 | 0.505 | 0.480 |
| Balanced near slices | 0.232 | 0.257 | 0.604 | 0.611 |
| Balanced far | 1.677 | 1.544 | 3.186 | 3.132 |
| Ultra build | n/a | 0.030 | n/a | 0.045 |
| Ultra light map | 0.265 | 0.269 | 0.803 | 0.829 |
| Ultra near slices | 0.498 | 0.578 | 1.566 | 1.605 |
| Ultra far | 3.040 | 2.593 | 5.460 | 5.179 |

The far pass saved more than the extra work in the other three passes on this route.
The route has no active smoke emitter. Near slices cost more in both profiles and Ultra
still exceeds 16.67 ms at p95. Run-to-run variation limits conclusions about whole-frame
speed. No matching UE scene was timed.

### Earlier lighting experiments

Both renderers below used the corrected timer on the same RTX 3080. The current column in these
two historical tables refers to the lighting changes before the spatial tree. Whole-frame times are in ms.
The last column gives the peak GPU utilisation before and after each run, in per cent.

| Profile | Earlier median | Current median | Earlier p95 | Current p95 | Earlier, current loads |
| --- | ---: | ---: | ---: | ---: | --- |
| Fast | 9.95 | 10.71 | 14.30 | 14.93 | 19/6, 5/9 |
| Balanced | 10.88 | 11.42 | 15.58 | 15.67 | 9/4, 12/15 |
| Ultra | 14.03 | 14.06 | 20.55 | 18.98 | 12/11, 9/11 |
| Fast repeat | 10.42 | 10.89 | 14.22 | 14.61 | 10/9, 10/8 |
| Balanced repeat | 11.62 | 10.99 | 15.77 | 15.34 | 16/8, 12/12 |
| Ultra repeat | 13.77 | 13.20 | 20.61 | 18.86 | 8/7, 16/7 |

The two Balanced comparisons disagree on the sign of the median change. An additional run of
the earlier Balanced renderer gave 11.37 ms median and 15.92 ms p95. Both Ultra comparisons
show a reduction in the slowest frames. Fast paid 0.47 to 0.76 ms in median frame time to reach
the transmission target.

Run `npm run bench:planet -- ultra --passes` for a separate breakdown. Consecutive timestamps
include the intervening barriers and copies. Shade includes terrain, sky and orbital integration.
The mean divides by all 240 frames, including 65 frames without local weather work. The p95 column
counts only the 175 calls to each pass. These are separate instrumented runs.

| Profile and pass | Earlier ms/frame | Current ms/frame | Earlier p95 ms/call | Current p95 ms/call |
| --- | ---: | ---: | ---: | ---: |
| Balanced near slices | 0.196 | 0.236 | 0.509 | 0.607 |
| Balanced far | 1.691 | 1.721 | 3.459 | 3.255 |
| Ultra near slices | 0.464 | 0.512 | 1.379 | 1.556 |
| Ultra far | 3.713 | 3.183 | 8.467 | 5.550 |

Ultra spends more on near shadows but less in the far pass. Its p95 still exceeds a 16.67 ms
whole-frame GPU budget. The Balanced far mean varied from 1.691 to 1.830 ms across two earlier
runs. The additional height bounds take eight bytes of buffer data. Peak device allocation and
other GPU models have not been measured.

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
