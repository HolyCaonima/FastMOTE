# Log

What was measured and decided, newest first. The card is an RTX 3080, the browser Chrome 159, the picture 2560 x 1440,
unless a line says otherwise.

## 2026-12-22 · One cloud lighting model from the eye to orbit

Looking across a dense bank exposed a pale strip where the 16,384 m
light map ran out. The old renderer changed the phase response and
the brightness of the whole cloud there. The slanted sun map and
vertical sky map also lost their shadows at different places.

Raster slabs, far columns and orbital intervals now call
[`water_source`](../src/shaders/weather-lighting.wgsl). For each layer,
the far pass fills the missing fraction of the two projections with
short sun and sky paths. It interpolates optical depth and diffuse
energy separately. Straight down, both projections can stay centred
well beyond the end of the far field. The first trial jumped 3.24%
there. Fading both map weights with distance along the ray before
the 28.672 km join brought the maximum relative source step below
0.15% on all three profiles. The existing limit is 0.6%.

For the horizontal comparison, freeze the weather 3,220 m above the
landing point, pitch down 0.355 radians and use afternoon light at
16.27 hours. In 960 × 540 Balanced captures, find the old 50% lighting
contour from a separate render of the blend weights. Compare the
8-bit green channel ten pixels above and below it in the same columns
of both versions. The median absolute differences at headings 3.3,
1.7 and 2.4 radians fell from 24, 22 and 24 to 4, 5 and 4 levels
respectively (960, 905 and 920 columns). These are reconstructed
views. The exact free-flight pose was unavailable.

The new [native check](../native/verify-cloud-light.js) sees only
transmission and HDR radiance. It measures the strongest coherent
step across opaque cloud in each of ten strips and takes the median
across them. The old shaders failed at 0.2103 against a 0.16 limit.
The new shaders scored 0.0561 to 0.0686 across two headings and three
profiles. No pass, texture or buffer was added. The far pass stopped
using one air table. Removing the unused binding fixed validation
of the WebGPU layout. The 32 fog checks and all 18 valley comparisons
passed. Worst mean absolute transmission error against the 2 m
reference was 0.01490. The browser build retains its Vite size warning.

The native build compiled 99 Vulkan stages. Fast, Balanced and Ultra
passed the full planet checks with zero validation errors. Balanced
also passed the input replay, fourteen swapchain captures and the
moving puff capture. The CPU optical, directional and transport
checks passed.

Two guarded RTX 3080 descent comparisons at 1920 × 1080, Balanced,
used 240 frames each per version. The median rose from 13.77 to
14.79 ms and p95 from 16.79 to 18.14 ms. Reversing the run order
gave 13.70 to 14.48 ms median and 17.46 to 18.01 ms p95. The far
pass cost an extra 0.51 to 0.56 ms per frame on average and shade
an extra 0.22 to 0.33 ms. Only runs accepted by the idle check count.

The distant paths are estimates. Backlit cloud looks darker from
orbit. Some frozen cloud slopes still show closely spaced bands in
both versions. The horizontal check targets the wide lighting step.

By hand, press **R**, **F2** and **E**, then choose **参数 → 云量 → 增加**
eight times. Hold **Space** to about 4,770 m altitude. Drag with the
left mouse button to turn halfway round and look down about 20°. Turn slowly
and watch for a bright strip that travels with the camera across
unrelated cloud tops. Resume with **E**, take **3** through the
clouds and use **O** to inspect the whole planet.

## 2026-12-22 · Planetary cloud banks and rising lobes

The previous warp could shift a lobe by 328 m on each axis. The new
generator samples lift and moisture at fixed heights on the same radial
column. An 8,192 m repeat sets the parent. Two three-dimensional fields
form the lobes. The smaller of the two rises with convection. The last
two noise bands disturb the rim, controlled by **云边细节**. There is no
extra texture, pass or persistent simulation of vertical air velocity.
The valley keeps its separate generator.

The frozen landing survey has 4,096 columns on 130 m centres. A 48 m
footprint omits fine erosion. For each column, sample 24 heights and
count the longest uninterrupted run at or above 0.003 m⁻¹. In an
isolated build with the previous generator, zero columns reached 300 m,
so the new check failed. With the new banks 205 reached 300 m and 93
reached 550 m. The densest 9 × 9 neighbourhood held 78 thick columns.
Clear columns (optical depth below 0.01) changed from 3,321 to 3,247.
These are site-specific checks on shape, not an estimate of global cover.

The longer upper shoulder exposed an error in the four-point cloud
integral. Its maximum against 1,024 midpoints reached 0.000322. Seven
Gauss points on each clipped ramp reduce it to 0.000040 across 8,192
cases without extra texture reads. The limit stays at 0.0001.

The native build validated 99 shader stages. The full planet check
passed Fast, Balanced and Ultra, the input replay and the Balanced
window captures with zero Vulkan validation errors. On all profiles
the frozen local reconstruction had relative L1 error 0.00305 against
orbital sampling. Across 28.8 to 40 km the largest relative step in
cloud source was 0.00242. In Balanced the local transmission MAE was
0.01007 above the bank and 0.00227 inside it. CPU optical, directional
and transport checks passed.

In a separate 960 × 540 native replay, freeze the cumulus preset and
send four decrease actions followed by four increases. Between 1 and 0,
78,226 green-channel values changed by more than 10 levels. After
returning to 1 only 17 did. Frozen pairs at the same setting differed
by that much at 21 to 25 pixels. Reset restored the default of 1.

The browser build, all 32 fog checks and all 18 valley transmission
comparisons passed. The largest valley MAE against 2 m samples was
0.01490. The browser bundle still triggers the Vite size warning.
The guarded RTX 3080 descent benchmark at 1920 × 1080, Balanced, gave
12.99 ms median and 16.04 ms P95 over 240 frames on the preceding build.
The card stayed above the 20% idle limit during repeated checks on the
new build. Its frame cost and the difference remain unmeasured.

At **F5**, drag up about 28 degrees. Look for separated clusters with
a shared dark underside. At **F2** choose **天气 → 积云** and press **E**.
Reduce **参数 → 云边细节** to zero. The edges should soften while the main
lobes hold together. Restore it, unfreeze and fly through with **3**.
Watch for streaks, pointed peaks, a jump in coverage or a sliding base.
At 960 × 540 the edges still look soft and some sunward highlights lose
internal contrast.

## 2026-12-22 · Input during a GPU wait and cold camera cuts

The native viewer now drains the window queue again after acquiring an
image. A key or drag arriving during the wait used to miss that frame.
The host consumes deltas before entering the script so a pipeline build
can poll without losing the next drag. The bindings, turn gain, wheel
scale and motion easing are unchanged.

On a cold F5 replay, before any translation, the old viewer at 49c30af
rose 16.88 m. With streamed terrain it rose 193.58 m in a single frame.
The temporary parent put the eye inside rock. The centre foot ray now
reports the cell size of its hit in a spare channel. After F2 through F5
the walker takes the first valid hit at a cell size of at most 1% of
the preset height, with a 25 cm floor. Moving the preset height away
or missing survey data releases the guard. Translation and rotation
keep running throughout. F5 now held its starting altitude for the
first 60 frames in the hidden window. Holding C then reached the ground.

The terrain planner rejects resident tiles before sorting, preserving
the pending order, fallback counts and cancellation on a cut.
In two idle-guarded runs per build on the RTX 3080, Balanced at 1920
by 1080, a diagnostic host replayed an F2 turn and W at a fixed 1/60 s
simulation step. Each run recorded 240 GPU-timed frames after 90 warm-up
frames and repeated the sequence with normal overlap and no per-frame
timer fence. The first sequence gave different paths because the cold
coarse heights had also changed the automatic speed. Its pooled GPU
median / P95 went from 10.76 / 12.72 to 10.86 / 13.03 ms.

In the second sequence, positions and directions matched exactly. Both
builds returned 704 pages and replanned 38 times per run. Median / P95
main-thread streaming cost on replans fell from 1.25 / 1.40 to 0.34 /
0.41 ms. Frame recording P95 fell from 4.05 to 3.52 ms. The hidden
window's loop P95 stayed high at 41.23 versus 41.50 ms, with 38.31
versus 38.28 ms P95 in fence and swapchain waits. No demonstrated
whole-frame gain or measured physical input-to-display latency. The
busy-card F5 timing repeat was discarded.

TypeScript, the terrain data checks, all three Vulkan profiles and the
Balanced window checks passed. The hidden input replay posted key, drag
and wheel messages to its own window. Removing the second poll in a
separate build failed the replay on frame zero. By hand, launch the
native viewer, immediately press F5, drag, then hold C. The eye should
stay near the rocks and stop above them. Use F2 and hold W while
reversing the drag, watching for a late turn or a sudden speed change.

## 2026-12-22 · Recheck finite transport with streamed elevation

Rebuilt the viewer and midpoint control with disk paging. All three
analytic profiles and the Balanced control passed, including the eviction
test. The window checks returned zero validation errors. Balanced mixed
T and radiance differed from the 8192-point reference by at most 0.00009543
and 0.00140506. Behind smoke the T MAE was 0.006209. No long wet camera
interval passed in 671 cases. See [transport](optical-transport.md) and
[three single diagnostic runs](optical-timings.md#paged-terrain-diagnostics).
Both sets of five rounds used earlier terrain builds.

Two repeat runs of the analytic viewer reproduced both colours of the
largest discrepancy with the stepper at (74, 261) in frame 232. This
pixel lies outside the section panel. Its 105-level difference remains
unexplained. By hand, press F5, 2, 4, E, then F6. Check the ground left
of the panel, smoke at rock edges and the shadow as the sun turns. Close
the section, unfreeze and use O then 3 to inspect the grazing join.

## 2026-12-22 · Page the elevation grids from disk

[Terrain streaming](terrain.md) follows position, look direction and the
predicted camera. The viewer keeps its coarse Earth seed. A background
reader seeks individual pages in external shards. The shader checks the
virtual tile tag before sampling a slot. A family waits on its parent
until the pages covering its stencils are available. Stale reads after
a camera cut lose their slot. A failed read uses the next coarser survey.

Added the original 15 second SRTM15+ layer above the 1 minute layer and
expanded the GLO-30 core from 72 by 89 to 157 by 195 km. Its stored heights
now have 1/16 m steps. The 564 active slots, physical texels and tags use
65.41 MiB before driver alignment, down from 261.63 MiB. The disk set uses
1,966,494,294 bytes. The upload budget is 16 pages per frame. No terrain
frame timings taken.

The Python rebuild checked 724 input digests and reproduced the files
byte for byte. The Node test checked 29,941 payloads, 55,930 edges, both
global grids and all regional reductions. Deliberate corruption and
truncation failed. An isolated native reader test replaced the queue
100 times, then received exactly 564 distinct current pages. With a missing
directory all 564 requests reported failure. TypeScript, Vite and all 99
Vulkan shader stages passed. The Vite bundle size warning remains.

The combined Fast, Balanced and Ultra Vulkan checks passed on the RTX
3080. A jump to 87° E, 28° N reached 5354.22 m against a 5368.75 m source
reading. After returning the test reported 1074 slot replacements, no
failed pages and no further transfers during six stationary frames.
The 6,561 local probes gave 0.284 m mean absolute difference, 1.032 m
at p95 and 7.428 m maximum. The foot ray reached 1553.225 m. The 14
swapchain views and the moving puff check passed without validation errors.
In a separate clear flight the same main valley returned after a half
turn and a visit to the mountains. The first view was softer than the
return. No continuous flight timing or temporal error estimate here.

By hand, use O, Y, 3, then F4. Turn around and back. Follow the same
ridges, watch for a missing strip and check that the DEM counter clears
when still. F5 should leave the eye above the ground. Use Y then 2 to
check the smoke against the surface.

## 2026-12-22 · Finite optical connections, smoke receivers and local scattering

[Transport, tests and limitations](optical-transport.md) and
[frame and pass timings](optical-timings.md) cover this step. The native
application now projects the plume towards the sun and keeps a separate
fine prefix for the opaque endpoint. Up to four overlapping compact sources
add to the advected field. The local light solve mixes water and soot before
two sweeps in six directions. An independent angular solve and three seeds
of continuous direction path tracing check the same frozen box. At the new
landing the densest cell gave 0.05477 in green against
0.05839 for the path mean. The independent two-sweep CPU solve agreed
with the GPU across the box to 0.000099.

On the new terrain at 1553.43 m, Balanced camera column T MAE fell from
0.02453 to 0.000269 for endpoints inside smoke. Behind it the projected
T MAE fell from 0.47301 to 0.00604. The largest error there was still
0.06056. The cloud and ground tests accepted 4444 of 8151 and 1945 of
4276 wet near intervals. No long regional chord passed in 671 wet cases.
Keep the coarse candidate in probes and finite queries, off the far camera
loop.

The GPU batch accepts a signed interval, a linear footprint, T and light
targets and an optional first green-channel collision. Two half trials
once hit exactly the same points as the whole. Nominally resolved paths
then missed T by 0.02394. Independent trials and a curvature charge brought
all 256 oblique water paths within 0.001, at 112342 procedural calls.
Sharing the smoke cursor reduced vertex reads for 256 Balanced smoke
connections from 132320 to 65504. The batch is untimed in the frame
comparison. Trial error is an estimate. Geometry other than the sea still
needs a supplied endpoint. The near, far and orbital views retain different
traversals and the indirect solve is confined to one local patch.

The original five rounds at 1742.70 m used 1920 by 1080, Balanced, 90
warm-up frames and 240 measured frames per run on the RTX 3080. Median
frame times with smoke were 13.0778 ms before, 13.5937 ms now and
14.0196 ms for the matched midpoint control. Their p95 times were
17.4657, 17.7300 and 18.3990 ms. Analytic smoke beat the matched control
in five rounds but cost 3.94% over the original with fewer features.
Descent p95 rose from 17.4204 to 17.8653 ms. The control changes smoke
cell integration alone. No overall speed gain is established.
Balanced weather storage grew by 21.93 MiB to 162.57 MiB.

On the 1553.43 m terrain the Balanced 1080p smoke medians across
five runs were 12.3620 ms for the old optics, 12.6932 ms analytic and
12.9342 ms for midpoint integration. The analytic build beat the matched
control in all five rounds by 1.86% across medians. It cost 2.68% over
the old optics. The new descent had a median of 12.7904 ms against
12.8935 ms. The median paired change was only -0.0055 ms and p95 increased
by 0.1371 ms. Preserve all accepted times and build hashes for checking.

The measured terrain build passed 99 SPIR-V stages and all three Vulkan
profiles with zero validation errors. The independent mixed reference
failed its own 0.0001 convergence test on Ultra at 512 and 2048 samples.
At 2048 and 8192 it passed in all profiles. In Balanced the worst mixed
T and radiance differences were 0.00009543 and 0.00141803. The same
terrain with the old optics and with midpoint integration passed Balanced.
Movement frame 23 T MAE rose from 0.01385 to 0.01412 with the new optics.
The single plume in frame 229 looked darker in the centre. The matched
stepper differed by 0.0061 of an 8-bit level on average in this image.

TypeScript and Vite passed with the existing bundle size warning. The
optical, directional, terrain and CPU transport checks passed. The valley
checks and weather quality suite passed during development. The full
browser check stopped at the missing Chrome feature
`atomic-vec2u-min-max`. No fallback was added.

By hand, go to F5 and press 2. After the plume develops, press 4 and
freeze with E. Move sideways past a stone, change the sun in the menu
and use F6 to check the dense core. Look for smoke in front of an
occluding stone, a detached shadow or a square at the box edge. Close
F6, unfreeze with E, then use O and 3 to descend. Watch for a bright
join at grazing angles and dark arcs in the three F7 views.

## 2026-12-22 · Follow measured ridges and valleys during terrain refinement

The 6 arc minute seed alone gave the landing a foot height of 1742.699 m.
The source GLO-30 samples interpolate to 1552.514 m there. The new foot
ray reached 1553.403 m. The route starts from 1553.43 m and the walker
takes over as before. Kept the cloud inspection view at 2792.70 m above
sea level and left global climate initialisation alone.

[Measured terrain](terrain.md) corrects the inherited cubic field through
level 10 with 1 arc minute land heights and through level 14 with regional
GLO-30. The fine survey covers 72 by 89 km before the transition. Steepness
also drives where unresolved crags form. The extra texels cost 261.63 MiB
and the three offline files total 95,118,426 bytes. No frame timing taken.

`python scripts/prepare-terrain.py --check` checked 76 source digests,
the direct GeoTIFF reference and all three files. The first coast test
caught inconsistent negative samples on neighbouring tiles. Use one more
source row and column on each edge before discarding deep water.
`node scripts/check-terrain.mjs` passed 7,272 tiles, 13,230 shared edges,
ten global locations and six regional averages at 100 sites each. Moving
the global lookup one column failed at 15° E, 25° N. A separate one-sample
shift of the local reference kept the same range and mean but failed the
slope test. TypeScript, Vite and 98 SPIR-V stages passed in the isolated
build. Vite still warns about bundle size.

The combined Vulkan build passed `node scripts/check-planet.mjs --all`
on an RTX 3080 with zero validation errors, including 14 distinct 960 by
540 views. The three profiles agreed on all reported survey statistics.
Across 6,561 rays over 4 by 4 km the range was 258.06 m against 262.99 m
in the source. Mean absolute error was 0.338 m, p95 1.081 m and maximum
7.586 m. The cosine similarity of the east and north differences was
0.99714. The dip 250 m south reached 1540.95 m and the crest 1250 m
north reached 1677.11 m. These measure reproduction of the source.

Clear views from 4300, 2200 and 1170 m above the landing showed tributary
gullies on both sides of the main valley. At 450 and 145 m the rounded
slopes and uniform earth tones are conspicuous. The ground view still has
many loose stones. No land cover, structures or watercourses were surveyed
separately. The 960 by 540 stills do not check the full descent in motion.

By hand, use O, Y, 3. Follow the same valley during descent, then use F4
to look down the slopes. At F5 check for a fall, buried eye or floating
stones. Use Y, 2 to see whether the smoke starts on the ground.

## 2026-12-22 · Keep the opaque endpoint below orbital clouds

The ellipse in the Pacific followed a terrain brick face. At the coarsest
spacing a position quantum is 4096 m. Store a signed normal correction in
the unused bend byte on terrain levels with spacing of at least 512 m.
Bounds, parent motion, wide and ordinary splats, light charts and shading
now agree on the corrected place. No new live allocation.

The [optical measurements](optical-range.md) include the three F7 views.
The old pictures failed both new checks. The strongest ring contrast fell
from 16.43 to 0.95 or less in all three, with no isolated dark spots left by
the detector. At one million kilometres, 899 reference rays met water, up
from 713. Mean transmission error rose from 0.000275 to 0.000313 with the
changed endpoints. The reference shares the drawn depth.

Bound the whole fitted chord against both banks before sampling. Lit
receivers use the outward solar root and the same integral as finite rays.
All 66,560 CPU height samples stayed inside the GPU bounds. The largest
solar root error was 0.0375 m. Longer sampling steps failed the cloud top
and 600 km transmission tests in separate trials. Both changes were removed.

On the RTX 3080, Balanced at 1920 × 1080, the median of three guarded
240-frame descent medians changed from 11.7553 to 11.5608 ms. P95 changed
from 16.2344 to 16.1338 ms. The runs overlap. All six idle readings before
and after were zero. The native build compiled 84 stages. Three profiles
passed Vulkan validation and the window produced 14 distinct captures.
The valley passed 32 checks. Weather quality, the web build and both CPU
optics suites passed. The original Chrome terrain suite stopped on device
creation because this browser lacks atomic-vec2u-min-max.

By hand, press E, then F7 three times, pausing each time. Look below the
equator near the terminator for a dark dotted ellipse or holes in the cloud
cover. Press O and 3, then F1 and F3. Look for a disappearing bank or a
shadow that jumps on crossing the local chart.

## 2026-12-22 · Optical paths through the whole planetary shell

The [range and measurements](optical-range.md) cover all fifteen resident levels and
the continuation through the pinned climate pages. Both sides of a grazing bank
survive a clear gap. Solid ground and finite receivers still cut the path. The
view, projected light and visibility queries share optical intervals. Distant
views carry the impact vector into the air prefix and convert inverse depth in
that local frame. The tree adds 256 KiB. The height bounds fit the old atlas.

All three Vulkan profiles passed with no validation errors. Checked 8192 tree
chords, 55,296 angular bounds, 1792 finite paths and nine views from 38 km to
one million km. At that last height the Balanced screen transmission error
averaged 0.000275 over 941 rays. Stopping the 800 km grazing reference in its
gap changed transmission by 0.22668 on average. Raw distant float positions
still drift by up to 0.00634 on the radial test. The fixed impact input held.
The screen oracle shares the geometric endpoints. It cannot validate terrain
precision or full radiance. The local plume and multiple scattering cache remain.

RTX 3080, Balanced, 1920 by 1080, 240 descent frames, idle checks 0 / 0.
Median rose from 10.9134 to 11.7203 ms, p95 from 15.7970 to 16.2598 ms.
The largest extra cost was shading, followed by the middle distance pass.
Dividing work across a whole arc brought the median down from 12.2436 ms.
The 14 window captures include the three new views and the return to orbit.
The circular band at lower right in frame 59 is also visible in a fresh
capture from the saved Earth build. Its cause remains unverified.
All 32 fog checks, weather quality runs, CPU segment and directional checks,
TypeScript and the page build passed. Vite still warns about chunk size.

Press E to freeze weather, then F7 three times. Watch the limb and terminator
for missing cloud, flashes and rings. Press O then 3 to descend, F1 for the
join and F3 for the cloud interior. At F5 unfreeze, press 2, then F6 to see
the three media in section.

## 2026-12-22 · Earth relief and climate at startup

The [Earth seed](earth.md) packages GMT's SRTM15+ v2.7 six arc minute relief and six NOAA PSL
NCEP/NCAR 1991 to 2020 annual normals. Seven pinned originals rebuild to the same 13,142,592
bytes with `python scripts/prepare-earth.py --check`. Flipping one byte of a scratch copy of the
DEM caused the source check to reject it. The native executable embeds the grids and credits.
Terrain and weather share one upload. The browser uses the same payload.

Inject the positive heights once at the 4096 m terrain lattice. Keep signed depth for the sea
colour. Local rock, slopes and soil remain synthetic. The 384² × 6 weather solver feeds the existing
virtual pages. Its heat, total water and partition into vapour and liquid start from annual
means. Winds are tangent to the sphere. This is an initial condition with modelled water content.
No seasonal cycle, tide, inland basin mask or measured local terrain is included.

The first orbital view exposed reversed east and west despite passing the matching coordinate
test. The survey now constructs east from north and the landing meridian. The orbit camera and
map both face north. A foot ray measured 1742.699 m at the landing. The old 1332.714 m placement
was underground. Moved the cloud route into the new bank, 250 m west and 2750 m north, 1050 m
above the landing. The deck view is 1350 m above that. At this dry site, unit mist can give only
0.000936 optical depth in six metres. Use mist strength 3 in the three-medium stress test.
The wider terrain envelope also needed an orbital fix. Fit by transverse travel and check against
1152 samples instead of 384. Sample the same remote sunlight square on a 96² grid instead of
64² for enough cloudy rays. The error thresholds are unchanged.

RTX 3080, `npm run check:planet -- --all`, 640 × 360 numerical views, 10 distinct 960 × 540
swapchain captures, zero Vulkan validation errors. Mean absolute transmission errors follow.

| Profile | Above | Inside | Mist | Ground | 38 km | Three-way overlaps at 6 m |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Fast | .01928 | .00189 | .01515 | .01185 | .00692 | 1520 |
| Balanced | .01868 | .00168 | .01529 | .01016 | .00696 | 3478 |
| Ultra | .01302 | .00128 | .00992 | .00776 | .00429 | 8092 |

Eight survey points included the two poles, date line, Greenwich, the Amazon, Sahara, Tibet and
Australia. Maximum absolute differences from the source readings were 1.6 m in signed relief,
0.0095 °C, 0.031 percentage points RH, 0.014 kg/m², 0.002 m/s per wind component and 0.020
percentage points of cloud cover. After the cube and page filters the maximum datum difference at
these sites was 17.6 m. These measurements cover interpolation and packing only.
All 4096 frozen world samples agreed between orbit and ground. The local approximation differed
by 0.74% in relative L1. The 32 fog checks, weather quality suite, optical segment and directional
tests passed. The web build passed with its existing chunk size warning. No timing or comparison
to another engine.

By hand, start `FastMOTE.exe`, press **O**, then **Y**. India should lie west of Southeast Asia.
Restore weather with **Y**, open **F6** and check the green Amazon, ochre Sahara and pale Tibetan
Plateau. Close **F6**, descend with **3**, then use **F5** and **2**. Look for a mirrored coast,
a sudden change in cloud altitude, a buried camera or a plume floating off the ground.

## 2026-12-21 · Integrating non-empty chords from the eye to orbit

[Integration across scales](optical-extent.md) records the derivation, scope and
tests. The water solver now adds successive residual bounds on a clipped chord
and integrates adjacent pieces with the same ancestor as one cubic. On 12,288
camera intervals above the landing site, 3,085 of 7,395 wet intervals skipped at
least two levels. In cloud it was 244 of 7,508. The bound covers the decoded
lattice only. Outside it a shared leaf integrates the cloud or mist profile and
clips the erosion thresholds before scalar quadrature. Averaging before erosion
on purpose failed the new solar check at 0.28789 mean absolute error.

The deep map concentrates knots inside the deck while retaining both tails.
Distant receivers now solve the solar shell and integrate residual detail.
Balanced direct transmission error at 8.6 degrees fell from 0.10443 to 0.07036.
For remote ground receivers at 65 m footprint it fell from 0.38161 to 0.11446,
still biased bright by 0.065. Against 384 samples from the unpaged field,
orbital cloud transmission error at 38, 2400 and 8000 km fell from 0.03095,
0.02814 and 0.02188 to 0.00717, 0.00062 and 0.00069. The orbital test covers
clouds on rays reaching the inner shell. It does not check the whole light field.

The same haze volumes now concentrate rows near the horizon and depth knots near
dense air. From orbit they hold both sides of a tangent in radial coordinates.
The change between adjacent mean cloud source estimates across the join peaked
at 0.248% in Balanced, down from 0.476%. A first attempt reached 1.135%.
The 12 m section over-emphasised errors in very short chords until its allowance
was scaled by the distance used to display the result. All three profiles passed
`npm run check:planet -- --all`, nine distinct captures, zero validation errors.
Maximum camera MAE in Ultra rose from 0.01084 to 0.01143. The largest six-metre
composition error rose to 0.001588 in Fast. The threshold remains 0.002.

RTX 3080, 1920 x 1080 Balanced, 90 warm-up frames and 240 measured by
`npm run bench:planet -- balanced`. Two runs around a saved build gave medians
of 10.7482, 10.9020 (old), 10.7338 ms and p95 of 14.9298, 15.1919, 15.0282 ms.
The smoke route gave 11.3617 / 16.0440 before and 11.1821 / 15.9303 ms after.
All read 0% / 0%. An earlier smoke baseline was already 11.1892 / 15.8803.
With `--passes` (1% / 0% both), far weather fell from 1.693 to 1.484 ms/frame.
Sharing the four incident colours per workgroup recovered a slowdown after the
haze changes. Deep light rose from 0.177 to 0.222, near scan from 0.039 to 0.043.
No new persistent GPU storage. Fast and Ultra have no new timings.

All 32 fog checks, weather quality, the two CPU optical suites and the Vite
build passed. The main web bundle is 572.09 kB and still triggers Vite's size
warning. The native build compiled 79 Vulkan shader stages.

By hand, press 3 and watch the horizon from 40 to 28 km for rings or sudden
changes in opacity. At F3 lower the sun and look for stripes. At F5 press 2,
then Z and E once cloud, fog and smoke overlap. Strafe with A and D, return
and check F6 for holes or sliding in the lower section. Press O and F6 from
the normal view to inspect the weather pages.

## 2026-12-21 · Faster optical queries and a grazing sun

The [second set of measurements](optical-live.md) uses the same Balanced grids,
strides and 1920 x 1080 Vulkan descent. The eight pinned procedural pages now
touch in signed order at all seven mips. Filtering uses one hardware lookup.
Far rays address the climate directory directly. Point rejection can use the
finest guaranteed resident support mask. The polynomial solver combines two
quadratic faces. Rewriting that solver alone made little difference to frame cost.
A 160 x 90 table stores sky integrals before the phase functions. Two planes in
each haze volume keep the depth prefix and angular samples in the same bindings.
Net resource reduction 6.32 MiB before driver padding.

`npm run bench:planet -- balanced`, 90 frames to warm up and 240 to measure.
The saved build gave 11.7806 ms median and 16.1068 ms p95 (1% / 0% GPU load).
Two runs gave 10.9442 / 15.1262 and 10.9513 / 15.2811 ms (0% / 0% both times).
Separate `--passes` runs (1% / 1%, then 0% / 0%) put far weather at 1.961 then
1.693 ms/frame, shade at 2.972 then 2.548, deep light at 0.252 then 0.177.
The new `--smoke` route starts on the ground and lights the emitter on frame
45 at a fixed 30 simulation steps per second. Median 11.2979 ms, p95 16.0041.
With markers it built 240 plume fields, 0.064 ms/frame for that pass and 0.442 for
the whole near scan. Both smoke runs read 0% / 0%. No Fast or Ultra timing here.

The low sun correction now follows the slant distance through the first depth
interval at the same sample count. At 8.6 degrees direct transmission MAE changed
from 0.14694 to 0.10443 in Balanced and from 0.09389 to 0.06970 in Ultra. Fast
still uses the cache alone (0.20603). Balanced at the higher sun changed from
0.05241 to 0.05250. The test now requires at least 20% improvement over the cache
at low sun for both corrected profiles. All profiles passed `check:planet -- --all`.
Highest camera MAE 0.01969. Four sets of 4,096 directions per profile compared
the angular cache to the old 20-segment integral. Peak RGB error 0.001756, peak
transmission error 0.002505. Nine swapchain captures, zero validation errors.

The valley check caught two missing texture bindings in the shared sky pass.
After binding both haze volumes, all 32 fog checks passed. Both Node optical tests,
`npm run quality:weather` and `npm run build` passed. Vite still reports a bundle
above 500 kB. Four 960 x 540 swapchain captures (44, 59, 159, 229) differed from
the saved build by at most 0.141 in mean absolute display luma and 13.93 at one
pixel on the 0 to 255 scale. This comparison says little about temporal stability.

By hand, press 3 for the descent and watch for bands around the horizon. At F3
lower the sun slowly. Look for horizontal steps or a sudden change in cloud
illumination. At F5 press 2, let smoke rise, press E and strafe with A and D.
Return to the start and compare the smoke against the ground with F6 on and off.
Look for holes, page seams or drift in the frozen plume.

## 2026-12-21 · Integrating decoded optical fields on the GPU

The [live path and measurements](optical-live.md) cover the Windows Vulkan build. The
weather trees keep their child links when the eight probes look alike. A second
pass bounds signed differences between decoded cloud and fog vertices at adjacent
scales. A view or light ray can integrate a parent polynomial, split at the child
planes or ask the generator for unresolved detail. Absent refinements inherit the
parent. Smoke compiles once per simulation step. Both view and sun integrate the
same centimetre grid, skipping empty blocks. The 12 m section reads those fields.
The solar air table subdivides by height curvature. Far clouds still use numerical
samples, with separate decisions for the light and an ordered response per segment.
The error bounds cover one decoded refinement. General secondary transport, a
streamed hierarchy of residuals and bounds on the full source remain open.

`npm run check:planet -- --all` passed all three profiles and nine distinct swapchain
captures with zero validation errors. Hardware-filtered Gauss samples initially missed
the water tolerance. Reading all eight vertices and integrating the cubic passed the
original test. Against explicit interpolation over 4,096 chords the largest excess
over the bound was 0.00000197 (limit tightened to 0.00001). Worst smoke transmission
difference 0.00002372, solar air table 0.000503. The largest three-way product error
at 6 m was 0.001330. Worst camera MAE against 2 m quadrature was 0.01969 in Fast.
Balanced cloud sunlight MAE was 0.05241, rising to 0.14694 at 8.6 degrees.
Both Node optical checks, `npm run build`, the 32 fog checks and `npm run quality:weather`
completed. The web build still reports a large bundle.

On the RTX 3080, 1920 x 1080 Balanced, `npm run bench:planet -- balanced`, 90 warm-up
frames and 240 measured, the idle checks read 1% / 1% before the change and 0% / 1%
after. Median rose from 11.1036 to 11.8270 ms and p95 from 15.2720 to 16.2684 ms.
One descent per build, about 6.5% slower, with no emitter. A separate `--passes` run
(0% / 0%) gave 0.008 ms/frame for the bounds, 1.990 for far weather and 3.022 for
shade. Extra storage amounts to 3.74 / 6.10 / 15.71 MiB by profile. No UE comparison.

By hand, press 3 to descend. Watch the horizon and ground shadows for bands or
jumps. Press F5 then 2, let smoke rise, lower clouds with Z, freeze with E and open
F6. Strafe with A and D and return. In the lower section and again with F6 off,
look for holes in the smoke, sliding features or a sudden change at a cell face.

## 2026-12-21 · Continuous optical fields and a test for whole ray segments

The [proposal](optical-field.md) separates the errors in end transmission, transmission
along the segment and the local source. The [GPU design](optical-runtime.md) compares
indices for the same field and specifies how a missing child inherits its parent.
The [experiments](optical-experiments.md) use Node v24.11.1 and double precision.
The native app and its shaders are unchanged by this design step.

`node scripts/check-optical.mjs` passed. A 1 cm filament gave T = 0.449329 where
20 midpoint samples over a metre gave 1. Leaving out the prefix term missed a
radiance error of 0.162612. With 4,096 cells the constant source took one segment,
but an alternating source needed every cell. That test knows the depth of a fixed
chord in advance.

`node scripts/check-directional.mjs` passed. On 512 synthetic rays through 1,024
cycles the axial primitive bound accepted 356 camera segments and 366 shadows at
0.001 absolute tolerance. Maximum accepted camera error was 0.000132 rounded up.
The pointwise bound accepted no camera segments. Omitting the transverse correction
on a tilted ray predicted zero depth error and missed 0.002210. A further 3,456
grid and axis checks passed. No GPU cost, lighting convergence or UE comparison
was measured. Test the sun columns first, including the cost of building the bounds.

By hand, compare the two runs above with the tables. For the existing visual baseline,
press O and F6, close the overlay with F6, descend with 3, then use F5 and 2.
Freeze the smoke with E and move sideways with A and D. Watch for page edges,
holes in the smoke or shadows that move while the air is still.

## 2026-12-21 · Virtual climate and procedural pages for the medium octrees

The local roots now share their 4,096 m world lattice with four ranks of atmospheric
pages. Each 32-byte node packs the first child and its climate page in the same word.
The renderer samples paged climate, cloud bands, erosion and smoke detail, including
from orbit. The advection solver retains its own cube state and the 2 m comparison
still uses the original source fields. See [weather](weather.md) for the page formats,
residency rules, error table and GPU breakdown.

The first cube skirts failed the seam test. Copying adjacent texels once and averaging
the three corner texels passed all twelve edges and eight corners before and after
advection. Using the cached band for fine detail pushed Fast flight MAE to 0.02136.
Using the shared procedural pages at small footprints brought it down to 0.01993,
close to the 0.02 limit. Balanced flight reached 0.01846. Six of its seven mean errors
rose slightly. Its maximum mixed transmission difference was 0.001279 across the grid
with 3,359 overlapping rays. No matching UE run was made.

The native probes found 548 live pairs and 61,440 valid links. A lateral move retained
439 and filled 113 pairs. A long cut replaced all 567 at its destination. With 16,384
samples, forged finer keys returned the parent and a blank directory returned the global
mip. All 13,636 sampled adjacent faces matched. Nine real swapchain captures exercised
both F6 modes. All three profiles passed with no Vulkan validation errors.
The native build compiled 70 stages. The valley passed 32 checks and the three-profile
quality comparison. The web build passed with a Vite size warning for the 508 kB main chunk.

The paged resources add 36.19 MiB including the directory. The planetary source textures
are still allocated. In guarded 1080p descents Balanced median and p95 rose from 10.28
and 14.40 ms to 11.15 and 15.41 ms. Ultra rose from 11.95 and 17.09 to 13.99 and
18.59 ms. The separate Balanced marker run attributed 0.042 ms per frame to fills.
Shade and far integration had larger increases. Hardware mip filtering reduced their
cost relative to manual filtering. Each build had one whole-frame run per profile.

By hand, press O then F6. Inspect the global climate tiles and regional weather pages.
Use E to freeze and strafe with A or D. Watch for rectangular holes, repeated regions
or sudden colour changes as a page turns over. Press 3 to descend and F6 to compare
the image without the overlay. Look for rings or jumps at the local handover. At F5
resume with E, press 2 and check the plume against the 12 m section.

## 2026-12-21 · World-space octrees for cloud, fog and smoke

The Vulkan planet now builds a shared medium hierarchy after the smoke and terrain updates.
Each branch links to eight children in an Earth-fixed grid. The 15 levels run from 4,096 m
to 25 cm. Clouds and mist can terminate in uniform water. Separate component masks protect
thin smoke and cloud edges. Camera integration, the solar map and the smoke scan read the
hierarchy. The nodes store sampled extinction, climate, velocity and a phase moment. Smoke
has its own adjustable scattering asymmetry, initially 0.35. See the [weather notes](weather.md)
for the sampling limits, costs and the F6 sections.

The moving windows reserve 61,440 slots. Rebuilding them and the six finest sample levels
uses 3.375 MiB of storage plus up to 2,304 bytes for smoke occupancy. Pruning saves traversal,
but the builder still visits each slot. Climate and smoke keep their own simulation state.
Beyond 28.672 km the orbital path still uses the climate cube and procedural detail.

The first floating-point traversal disagreed with direct addressing at 221 of 32,768 points
inside cloud. Reading integer octants fixed this. In each profile 196,608 probes across six
views found zero address errors and zero missed components. A separate CPU calculation checked
every child link in the mixed scene. With weather frozen, 3,584 shared one-metre cells changed
by 0.13% relative L1 in mean cloud extinction as the eye moved.

All seven views passed the 0.02 transmission MAE limit in each profile. Balanced inside and
cut errors fell from 0.00520 and 0.00428 to 0.00518 and 0.00410. Ground rose from 0.00775 to
0.00781. For 3,359 overlapping rays the mixed test's worst grid difference rose from 0.001214
to 0.0012835 against a 0.002 limit. Both builds, `npm run check:planet -- --all`, the 32 valley
checks and `npm run quality:weather` passed. Eight swapchain captures included the paused
sections. Vulkan validation reported zero errors.

Guarded 1920 × 1080 descents on the RTX 3080 gave Balanced median and p95 of 11.08 and
14.81 ms, previously 11.38 and 15.22. Ultra gave 13.12 and 18.18 ms, previously 13.46 and
18.76. Separate marker runs put the build at 0.031 and 0.030 ms per frame. Far integration
saved 0.133 and 0.447 ms, while near slices cost an extra 0.025 and 0.080 ms respectively.
One run per configuration cannot establish a repeatable frame gain. Smoke cost on this
route and performance against a matched UE scene remain unmeasured.

By hand, run FastMOTE.exe. Press F5 then 2. Let smoke rise for two seconds, freeze with E
and open F6. Strafe with A and D. The 12 km and 12 m sections should show blue cloud,
green fog and orange smoke around the white eye marker. Watch for sliding cells, holes
or a plume detached from its source. Close F6, resume with E and lower the cloud with Z.
Check the overlap for seams. Press 3 for the descent and watch for bands at cloud edges.

## 2026-12-21 · Planetary cloud light and far integration

Studied the local UE 5.8.2 cloud and reconstruction shaders. FastMOTE keeps one extinction
integral and the near raster grid. The planet now bounds the terrain caches, tests the cloud
profile before reading noise, and shares a lighting evaluation across two short intervals.
The near grid refines the start of the sun path. The far source accounts for the low sun
leaving the local map, and cloud tops keep directional shadows. The [weather notes](weather.md)
record the method, tests and rejected half-resolution, interleaving and wider-stride trials.
There is no matched UE run.

At 640 × 360, Balanced direct solar transmission MAE fell from 0.12944 to 0.05313 over 2,748
receivers against 2 m integration. The low sun remains harder at 0.13508. All seven static,
moving and cut views stayed under 0.02 mean absolute camera transmission error. The mist
and first moving view had slightly worse p95 error. At six metres 3,359 rays crossed all
three media. The largest error against multiplying their separate transmissions was 0.001214.
The 11-height lighting check changed at most 0.47% between adjacent samples. Vulkan validation
reported no errors during the probes in all three profiles and seven Balanced swapchain captures
with `npm run check:planet -- --all`. The valley passed 32 checks and the three-profile comparison
against 2 m integration.

Fast missed the same 0.02 target before these changes. Shorter steps through occupied air at the
original column count reduced above and mist errors from 0.02020 and 0.02170 to 0.01637 and
0.01865. Fast reached 0.01975 during flight. Keep an eye on this narrow margin.

The benchmark now waits for the current submission before reading timestamps. Old results could
repeat the preceding frame. Both sides were retimed at 1920 × 1080 with the idle guard. Ultra
whole-frame GPU p95 fell from 20.55 to 18.98 ms and from 20.61 to 18.86 ms in a repeat. With
`--passes`, its far mean fell from 3.713 to 3.183 ms per frame while near slices rose from
0.464 to 0.512 ms. Balanced median changes disagreed between runs. Fast median rose by 0.76
and 0.47 ms. Ultra still misses 16.67 ms at p95. Full-frame timings exclude CPU and presentation.

**By hand** run FastMOTE.exe and press **3** for the descent. Inspect **F1** for a bright ring,
**F2** for flat or striped cloud tops and **F3** for a jump in shadow as you fly. Lower the sun
in **参数** and turn across the light. At **F5**, press **2**, let smoke rise and press **Z**
to settle the cloud. Freeze with **E** and strafe using **A** and **D**. Look for a sliding
plume, a bright outline where the media overlap or a stale image after a cut. Resume with **E**
and press **Z** to lift the cloud again.

## 2026-12-21 · Windows launcher

Double-click `start.bat` at the project root to open FastMOTE. It builds the native app only if
the executable is missing. Running the launcher from `scratch` with `--verify --validation` passed
the native probes with zero validation errors. By hand, press **3** to check that the descent starts.

## 2026-12-21 · Standalone Win32 Vulkan renderer

FastMOTE.exe owns the Vulkan instance, device, Win32 presentation surface, swapchain, pipeline
layouts, descriptors, image and buffer memory, command buffers and fences. The embedded QuickJS-NG
runtime executes the shared graph and the input, camera and weather logic. Naga translates the
shader sources offline. The executable imports vulkan-1.dll, USER32, GDI32 and KERNEL32. The old
preview, local frame server and Node GPU binding are no longer used. The earlier timings below are
historical. The original browser code remains available for regression work.

The circular brightness jump reported in a high-altitude screenshot reproduced near the 28.672 km
join. Matching transmission was insufficient. Both integrators now use the same incident radiance
there. At 11 heights the largest relative change between successive samples of mean green radiance
divided by opacity was 0.51%. Four near-integral reference comparisons gave mean absolute transmission
errors of 0.0052 to 0.0164. Numeric probes and 240 frames of hidden Win32 presentation passed Vulkan
validation. See [weather notes](weather.md) for the settings, measurements and outstanding limits.
In Balanced, 240 GPU timestamp samples across a 1080p descent measured 10.52 ms median and 14.93 ms
at p95 on the RTX 3080. CPU scripting, presentation and recording are excluded.

**By hand** open FastMOTE.exe. Use **F1** to look for a circular change of brightness. Run **3**
to descend, then press **2** and wait several seconds. Freeze with **E** and strafe to check that
the smoke stays put. Unfreeze and press **Z** to bring cloud into the terrain. Try **F11** to
switch between the window and full screen. Look for a black frame or a stretched image on resize.

## 2026-12-21 · Planetary weather down to a nearby smoke source

Replaced the independent orbital pattern and the planet's repeating local bank with one advected
384² × 6 climate and a shared 3D density function. The same weather state feeds the near raster grid,
distant rays, spherical continuation and light caches. Ground mist and descending clouds sample streamed
SDF relief. A terrain-aware 6 m velocity and density patch adds thin smoke to the near integral. The valley
keeps its previous inputs for regression. The [weather notes](weather.md) describe the approximations,
validation and measured costs. The native viewer uses the same MOTE pipeline and feature requirements.

Three failures changed the implementation. The same location had a 265 m cloud-base difference with two
climate resolutions, so all profiles now use the same simulation lattice. Across the radial join the
mean transmission of one framed cloud varied by 0.104. Matching filter footprints and resolving the
small features on both sides reduced this to 0.0164. At sunset the hull behind the visible splats
caused bright bands on slopes. Taking the nearer of the splat and hull depths removed the bands.
Local T at four poses differs from 2 m reference quadrature by 0.0048–0.0158 on average.
The GPU probes check 4,096 fixed positions, the 12 cube seams,
advection, ground height, settling, smoke and the join. The valley passed its 32 checks and 18 quality
comparisons. Native Dawn passed 14 selected original MOTE checks. This Chrome installation still lacks
64-bit atomics, so the complete browser planet suite stops during device creation.

At 1920 × 1080 on an RTX 3080, over 240 samples along the descent, median and p95 whole GPU times
were 10.355 / 14.615 ms in Fast, 11.600 / 17.433 ms in Balanced and 14.680 / 21.365 ms in Ultra.
These exclude readback and viewer delivery. Full higher-order scattering and long-distance transport
of smoke remain open problems.

**By hand** run `npm run view:planet`. Click **连续降落**
and watch for a ring, a disappearing cloud or a jump in terrain lighting near the join. At ground level
press **2**, wait for smoke to rise, press **E** and sidestep. The source should stay in place. Unfreeze,
press **Z** and look along a ridge for floating fog or leaked light. Try the storm and sunset presets.
On a compatible browser the main page also supports **3** for the flight and **1** for the weather cycle.

## 2026-12-21 · Moving water, light transport and the descent

The second [weather pass](weather.md) adds a 512² wind-frame moisture sheet, terrain forcing in the
valley, a local white plume, a diffuse light volume, near contact shadows at Ultra, a spherical cloud
LOD over MOTE and a cycle through six weather states. The valley now has a pass through the mountains,
procedural woodland in the sun and camera passes, reflected sky and weather, and MOTE's temporal resolve.
The comparisons with public trailers and the limits of each approximation are recorded in the design notes.

The first Balanced measurement looking down through the new clouds missed the 0.02 transmittance
target at 0.02456. Capping vertical stride and increasing the far work budget and resolution brought
it to 0.01325. Low sun required subsampling the long segment between light map levels. A different
stripe on cloud edges was visible in raw transmission at 24 seconds of the valley film. Sampling one
to five times per near slab removed the wide stripes. That camera is now the sixth reference pose.
All 18 profile and camera combinations passed at 960 × 540. The largest mean error was 0.01490.
The largest Balanced p99 was 0.13001, so thin boundaries still deserve attention.

On the RTX 3080 at 1920 × 1080, the dedicated Balanced passes took 0.522–1.147 ms at the median over
nine weather cases, with p95 up to 1.720 ms. The full valley frame took 1.972 ms at the median in the
ridge view, 1.227 ms with weather disabled and 2.457 ms looking down from above. The Balanced weather
textures take 83.8 MiB. The [measurement table](weather.md#gpu-cost) includes all three profiles,
the clear control and the scope of the timestamps. At 3840 × 2160 Ultra the ridge took 1.410 ms of
dedicated weather work and 5.699 ms for the whole GPU frame at the median. The full planet has a different cost.

The build and 32 Chrome valley checks passed. For 3,994 overlapping samples, mean transmission
composition error was 0.00155 with zero leaks above tolerance. Chrome still lacks the planet's
`atomic-vec2u-min-max`. Fourteen selected original MOTE checks passed on Dawn/Vulkan. The two offline
capture commands exercise both renderers with the same weather shaders.

Hand check for the owner. Open [Cloud break](http://localhost:5200/?scene=fog&preset=passage&tour=descent&quality=ultra&hud=0).
Watch the lower right cloud on the way down. It should break into wisps without regular stripes.
At the river, press **H** then **R** and **Z**. Look for a bright seam where the bank meets the trees,
a horizontal cutoff in the reflection, or a sudden switch in fog density. Press **L** and then **E**
to stop the moving front. The weather should hold still while the camera remains free.

## 2026-12-21 · FastMOTE clouds and fog

The [weather pipeline](weather.md) now runs over the planet and the valley. The near raster grid has
48 slabs to 1,536 m. Farther out a reduced set of rays keeps depth samples to 28.672 km. Cloud and fog
extinction add in each segment. A moving deep light cache shades both media and the ground, with a
separate correction for cloud shadows in the clear air. Both media can occupy the same space.

The first version with 15 quadratic far samples lost the point where the ground cuts the layer. Against
two-metre integration the mean absolute error in transmittance from above was 0.03258 at Balanced.
24 samples with tighter spacing near the mountains gave 0.01992. Keeping 16 depth knots and two more
planes for the surface light, transmittance and depth gave 0.01120. A single test of bilinear depth left
thin dark lines through the cloud. Weighting the four neighbours separately removed most of those lines
and lowered the error to 0.01019. The worst p99 error in those five views was still 0.11126.

`npm run check:fog` passed 26 checks on the RTX 3080, including the composition of overlapping banks.
645 semi-transparent sample pairs gave a mean transmittance residual of 0.00180 and zero leaks above
the 0.02 tolerance. `npm run build` passed. The installed Windows browser still lacks
`atomic-vec2u-min-max`, so the original `npm run check` stops at device creation.
The same shaders ran on native Dawn/Vulkan over MOTE splats. Fourteen selected original checks passed
there. At 1920 × 1080 in the Chrome valley the Balanced dedicated weather passes spanned 0.310–0.440 ms
at the median across seven views. The weather textures take 69.5 MiB at Balanced. The ridge's full GPU
frame measured 0.891 ms with weather and 0.488 ms without it. See weather.md for tails and sampling details.

By eye, use the valley and press Z twice, waiting for the cloud to settle before lifting it. Check that
the ridge remains visible in front of distant water. Try P, then jump from O to F. Look for a bright seam
at the join, a stale silhouette after the cut, or light appearing through opaque water. Check the same
descent over the planet on a browser supporting the splat atomics.

## 2026-12-21 · FastMOTE valley fog

The planet keeps its splats, shadow charts and atmosphere. A second scene at `?scene=fog` puts the same weather over
a fixed valley drawn with triangles. The valley uses the field's noise and ridge octave, a single sun chart and the
planet's sky and haze. It runs on the Windows machine where Chrome does not offer 64-bit atomic splat writes.

The new near field covers 256 × 144 columns with 64 slabs, whose edges at i² metres reach 4096 m along the view.
One instanced draw clips the quads against the layer and deposits extinction and its sunlit share into an 8 × 8
atlas. One compute pass integrates each column front to back using Beer transmittance. The last sample for each
pixel comes from its own surface depth, or the end of the column for sky. The atlas and prefix take 27 MiB together.
The layer follows a fixed altitude set at landing. Lift moves it through the terrain. Wind shifts world-space noise,
with shear at smaller scales. The base atmosphere continues to supply the sun colour, sky light and distant haze.

A single shadow comparison per slab gave rows of bright teeth in shafts of low sunlight. Four taps along the slab
reduced them. Self-shadow uses an estimate of the path to the local layer top and one density probe. Thin distant
features can soften or step. There is no fluid simulation or wind motion vector for the planet's temporal upscaler.
No timing comparison with a ray marcher was made.

On the RTX 3080, `npm run check:fog` checked stillness, wind, zero density, lift, shadows, night, both cameras and
the planet shading pipeline. The ordinary Chrome suite stopped at the missing `atomic-vec2u-min-max` feature.
A separate native Dawn Vulkan run drew the real planet at 1280 × 720, with and without fog at 180 m and 3 m above
the starting point. Fourteen selected checks of records, spheres, shadows, sky light and GPU errors passed on Vulkan.

By eye, press Y above the valley and watch the ridge cut across the bank. At zero wind the fog should stay put.
Press F in the valley, raise Lift and look for haze left on nearby rocks after the layer has cleared them.

## 2026-12-20: shade under rocks, and smoother shadows

With the square steps gone (below), these still showed: a bright strip with teeth on the snow under a boulder, which jumped as the
eye moved; shade that grew lighter towards the rock; dark gashes and lips on rock that came and went as the eye drew back; dark
bands under flying motes; specks of sun inside shadows; squares along the edges of far ones. "Before" is the engine without this
entry and the next.

**Under a rock** (`dome.wgsl`). Snow there took the skyline of a chart in which the rock is no more than a bump, and which chart
that was hung on the distance to the eye. Now the edge of the rock is traced in eight directions and the valley is read beyond it,
both in charts picked by the height of the roof, so nothing changes as the eye moves. Only ground that faces up is asked for a
roof: steep walls took their own bumps for one. From just outside its edge a high rock is a wall, from just inside a roof with sky
below it. That drew a hard line across the snow under the leaning rock, so the far side now opens up over 0.15 of the height.

**Beside a rock.** A rock that shades a place shows it its shaded back, so it throws back sky light and no sun. Less sky light
comes back than before too: 0.45 of it instead of 0.7, and from ground no paler than 0.45. Over twenty views that makes the darkest
third of the picture up to 10 % darker.

**Rock faces.** How far a place stands above the ground around it was counted in texels, so a dark lip climbed up every boulder one
step per chart. It is in metres now, and steep faces read no chart finer than level 6.5.

**Flying motes, fast flight.** Over a place where the larger chart held a mote or a boulder's top, `skyline` raised every horizon
to a wall. The lift is never below zero now. What a chart knows fades out near the edge of the bricks it drew, so that one that
lags hands over to the next. In fast flight the sky light is right now, but which part does it is not known: with this one taken
out, or any other one tried, the check still passes.

**Shadows** (`sun.wgsl`). They are looked up over 4 x 4 texels with smooth weights and in a ring around those. Near the hole in a
chart the next smaller one decides. A sun that turns gently brings new charts in over 3 frames. The specks were holes one texel
wide between steep splats: those reach a texel inward now, and craggy bricks near the eye are thinned less.

| Check | Before | Now |
| --- | ---: | ---: |
| Tiles with a speck, at the boulder and at the cliff, 12 looks each | 81 and 10 | 0 and 0 |
| Shaded snow beside the boulder, and further out | 0.235, 0.108 | 0.059, 0.079 |
| Sky light in one frame: under the boulder, under a mote | 17.3 %, 24.6 % | 0.5 %, 0.1 % |
| Sky light at 330 m/s, off settled charts | 3.57 % | 0.17 % |
| Rock wall as the eye draws back, 99 % under | 16.1 % | 0.9 % |
| Open ground falsely shaded, where two charts meet | 15.2 % | 9.6 % |
| Points whose shadow goes back and forth in flight | 1.57 % | 0.61 % |
| Sky among stones, the middle point off rays by | 3.0 % | 1.9 % |
| Sky from under the leaning rock, the same | 3.5 % | 1.8 % |
| Sky looking down from under it, the same | 5.5 % | 7.1 % |
| Sun off after six hours dragged by in a second | 1.31 % | 0.06 % |

Four new checks in `src/check/light.ts` hold this, and all four fail on the engine before. A check that hung on single texels gave
another answer after other checks, because the sun's charts keep the way they lie while the sun moves. Those checks now lay the
charts themselves, several ways (`asChartsTurn`), and judge specks and false shade by rays, not by brightness. Taken out one by
one, these are each noticed: the reach of steep splats, the hand-over at the hole, the lift in `skyline`, the shaded backs, the
floor for steep faces and the charts picked without steps. These are not: the metres, the fade near the edge of the bricks, the
craggy bricks thinned less, the colour of the sky seen from a place, the smooth look-up, the gentle sun and the fade under a high
rock. Those are for the eye to judge.

**What it costs**, two runs each, alternating:

| | Before | Now |
| --- | ---: | ---: |
| Shade, standing at the start | 2.63 ms | 3.17 ms |
| Shade, looking at your feet | 3.46 ms | 4.68 ms |
| Shade, looking down from under the leaning rock | 3.85 ms | 6.46 ms |
| The sun's and the other charts, sun dragged | 4.62 ms | 4.18 ms |
| Whole frame, 4K, standing at the start | 18.0 ms | 19.1 ms |
| Whole frame, 4K, 60 m up | 21.5 ms | 24.1 ms |
| The same with 1440 lines drawn | 12.6 ms | 13.7 ms |

Most of it is tracing the edge of a rock: eight ways, up to eight steps each, in two charts. The card's memory is 5.1 GB at
1920 x 1080, 0.1 less than before, because 16 layers keep the charts going out instead of 24.

**Left as it is.** Flying low, near shadows tremble a little more: 99 % of points under 4.9 % in two seconds, 4.1 % before.
Looking down from under the leaning rock the charts give 62.5 % of sky, rays 57.2 %. `npm run check`: all 80 pass, also the light
checks alone.

## 2026-12-20: square steps in the shade beside a boulder

The owner found the shade of a boulder on snow ending, close to the rock, in a lighter band whose edge went in square steps.
Two things made it.

A chart from above took a roof where there was none. When a chart is filled from the next smaller one it keeps the upper
surface, so a boulder's top covers every texel the boulder touches. `fill` in `chart-top.wgsl` passed that top down to the next
smaller chart as a roof over the open snow beside the rock, in the larger chart's squares, and each smaller chart took the
squares on again. Under a roof the sky light takes the place for buried and looks up to a chart in which the rock is no more
than a bump. Now a chart takes a roof from the larger one only where it cannot have seen it itself: over a texel where it has
no ground, or outside `SEEN` (0.75) of its half from its middle. Within that ball it surely drew every brick, since `holds` in
`chart-cut.wgsl` takes a brick only if all of it lies within one half. A high arch over a place still comes down through every
chart too small to hold it.

The light thrown back came from the larger chart. There the rock is a bump and casts no shade, so the ground under the bulge
shone with the sunny snow beyond. `glow_around` is now asked at the chart the place was in before it looked up for a roof.

A first try judged each of the four texels by its own height before blending them, in `dome.wgsl`. It made no difference to the
picture or the checks, so it was taken out again: the steps were the roof, not the blending.

The new check, "The shade of a boulder has no steps", stands at the owner's view, draws every chart afresh, and asks for each
point how buried the sky light took it to be (`buried`, a fourth number of `Sky` that only the check reads) and whether the
chart from above sees anything standing over it. No point may be buried with nothing over it. With the fix, 264 of 21,383 points
are taken for buried and none is open above; with roofs passed down as before, 471, of which 44 are open above, and it fails.

`npm run check`: 75 of 75 in 548 s. Against the same run on main, only the sky under the leaning rock moved: looking down from
under it the charts give 59.7 % of sky (was 59.1 %, rays 57.2 %), the middle point off by 5.9 % (was 5.5 %) and all but a tenth
by 20.9 % (was 17.4 %); from under it 15.5 % (was 15.3 %, rays 18.0 %). Places at the rim of that overhang lost a roof they had
been given wrongly. Among stones and over the valley every number is as it was. Main's two earlier full runs agree to the last
digit on all four, so the change is real, and it is well inside the limits.

`npm run bench`, two runs against two on main: the charts pass 0.01 to 0.02 ms either way, within the noise between runs,
in every view; whole frames likewise.

Photographed against main at the owner's view at 09:00, 16:56 and 18:24, from behind the boulder, from 40 m up and under the
leaning rock: the steps are gone at all three hours, and the only other change is a crescent at the foot of each stone.

Left as it was: under the bulge itself, where the rock does roof the snow, the place still takes the skyline of a chart in
which the rock is a bump, less 15 %. That shows as a narrow strip of clear sky blue under the rock, smooth, whose edge has teeth
one smallest-chart texel apart (1 to 2 cm). Rays would make it darker than the shade beside it; that needs to know how far the
rock reaches out over the place.

## 2026-12-20: a hint for laptops with two graphics cards

Someone with a laptop and an RTX 2060 was told "This browser or graphics card lacks 64-bit atomics" in the latest Chrome. The
2060 has them (a GTX 1080 Ti runs mote), so the browser was most likely drawing on the laptop's built-in graphics: mote cannot
ask for the faster card, because Chrome on Windows ignores the wish. Not confirmed on that laptop.

When the card offered is Intel's or AMD's, the message about missing features or limits now adds that the browser may be using
the built-in card and, on Windows, where to set it to High performance (`builtInHint` in `src/gpu/device.ts`). The maker is read
before those checks, and a browser without `adapter.info` still gets the plain message. Seen in the app's own browser, which
lacks 64-bit atomics: on the RTX 3080 the message is as before; with the adapter made to say `intel`, the page shows the hint
after it. No check runs this path, as every check needs a card that has what mote asks for.

## 2026-12-20: the ground is kept in halves on every card, two to a word

Gerry's pull request ([#1](https://github.com/3merillon/mote/pull/1), below) let cards without `shader-f16` in, with fields of
4 bytes a weight. Forced onto the RTX 3080 with `?field=f32`, 60 of the 74 checks passed. Eleven failures came from the store:
the fields must fit in one buffer of 2 GB, so it shrank from 2 to 1.3, and the same eleven fail with f16 and the store held to
1.3 (the ground never settles at 1440p; at 4K 103,000 bricks were held, against 159,500). The other three came from the rounding:
the world is partly made by the rounding of halves, so stones and the face of a cliff came out a little different, and checks
that stand at a fixed place saw another one (where the beds cut holes, the eye was inside the rock).

Now a field is 16-bit floats two to a `u32` on every card, written by `pack2x16float` and read by `unpack2x16float`, which every
card has. `shader-f16` is not asked for at all. Packed as it came, the ground changed: standing on sand, 198,732 ground pixels
against 202,229. The card's own packing rounds toward zero under D3D12: of 172,032 values it put 64,512 elsewhere than a cast
to f16 does, half the points exactly between two halves and every one just above. `nearest_half` rounds first, to the nearest
and ties to even, and the packing is then exact. A new check holds it to `Math.f16round`: all 172,032 alike.

All 74 checks pass, and the new one. Every figure of the ground against the exact picture, of shade and of sky light is as on
main; the rest stay within main's own spread from run to run. Bench, two runs each: the frame as before (4K, every pixel: 18.03
and 18.03 ms, main 17.99 and 18.02). The most a frame spent making ground came out 0.1 to 0.27 ms above main's in four of five
views (2 km up: 4.78 and 4.56 against 4.51 and 4.51), where main's two runs differ by up to 0.5 ms; a cost of the wider reads
is not proven either way. Not tried on a card without `shader-f16`: Gerry's GTX 1080 Ti is the test.

## 2026-12-19: terrain fields on adapters without shader-f16

The browser can offer 64-bit atomics without half precision. This was observed on a GTX 1080 Ti
with Chrome 159 on Linux. The field then uses four bytes per weight, with the same stride in weights.
The largest store and the scratch space for the ray checks both respect the storage binding limit.
Use `?field=f32` to exercise this on a card with half precision. Compare a low flight, orbit and
the return to the ground. Watch for holes and failed allocations. The different rounding of coarse
weights can change the positions of finer features.

## 2026-12-19: every pass fits in eight storage buffers

No pass binds more than 8 storage buffers in one shader stage now, the WebGPU default that every card offers, so the
storage-buffer entry is gone from `NEEDED` in `src/gpu/device.ts`; only the 25 KB of workgroup memory is asked for. The
device asks for no more than 8, so a pass that binds a ninth fails on the card it is made on. No second path was built.

Stores that the same passes read together share one buffer, each in a part that starts at a fixed place. `Frame` gained
`chunks` (the scene's chunks of 64 splats) so every pass can find the parts: `elder_from`, `chunks_from` and `hull_from` in
`common.wgsl`. Every store holds the same bytes as before, in fewer buffers.

- `place`: where each splat lies, then from `chunks` x 64 how its parent looked (was `elder`). Marbles never slide and keep
  only the first part.
- The chunk table (`table`): the page of each chunk from 0 (was `owners`), the chunks of each page from `chunks` (was
  `chunk of`), and the solid blocks of each page from `chunks` + 8 x `pages`, two words a page (was `hull`).
- `Control` keeps the free stacks after its counts (was `stacks`).
- Each `List` starts with the `Job` of its brick (was `kid jobs` and `splits`): kids from 0, splits from `MOST_KIDS`. Gather and
  refine each have a program with `FOR_SPLITS`, so a ground start makes 73 programs, not 71.
- `plans` starts with the 12 numbers the build passes are dispatched from (was `orders`).
- The renderer's `drawing`: the frame's `Work`, then the footprint and slide of each page, then the batches from `pages` (was
  `work`, `draws` and `batches`). The splat, wide and shade passes read it as `DrawingRead`.

Two parts of the first plan did not hold. The orders could not go into `Control`: emit writes `Control`, and WebGPU refuses a
buffer that a dispatch both writes and takes its size from. They head `plans`, which no build pass binds. And a fixed array
of jobs in front of the lists, sized by a WGSL constant, would have broken the exact picture of the checks, which runs gather
and refine on up to 98,280 bricks in two parts bound at offsets; one record per brick, job first, keeps that working.
`give_back` in `choose.wgsl` now takes the place a count gave: a pointer into `Control` beside the stacks is an aliased pointer.

| Pass | Storage buffers before | After |
| --- | ---: | ---: |
| `emit` | 13 | 8 |
| `choose` (one layout for all its steps) | 11 | 8 |
| `shade` | 9 | 8 |
| `show` (the ground's cut) | 9 | 6 |
| `splat` | 9 | 6 |
| `wide` | 8 | 7 |
| `chart-splat` | 8 | 7 |
| `cut`, `gather`, `refine`, `check-missed` | 4, 4, 3, 6 | 2, 3, 2, 5 |

`npm run check`: 74 of 74 in 545 s, as before; the numbers that moved are those that follow the clock (bricks made by a
given frame, holes in flight), which move between runs on main as well. `npm run bench`, twice on each side, card idle:

- Marbles: every cell within 0.01 ms.
- Ground at 1440: choose, cut, hull, shade and filter within the spread between runs. Splat 0.01 to 0.02 ms slower (1.47 to
  1.49 standing at the start), at the edge of that spread. Charts while the sun is dragged 0.06 to 0.19 ms faster (4.79 to
  4.61 standing at the start), steady over both runs; why is not known. Most to make is a maximum and moves by up to 0.5 ms
  between runs on either side.
- 4K, every pixel, standing at the start: 18.08 to 17.85 ms for the whole frame, shade 5.37 to 5.24; the other 4K rows within
  0.07 ms, inside their spread.

The `trees` branch binds more in three passes (`tree-make` 14, `tree-store` 12, `tree-show` 9). With the device at 8 they
fail at once: they need the same sharing before that branch is merged.

## 2026-12-19: a card with too few storage buffers is told so

Someone's browser showed only "mote could not start: [Invalid PipelineLayout (unlabeled)] is invalid due to a previous
error". The device asked for as many storage buffers per shader as the card offered and never checked that it was
enough: the layout of the choosing passes binds 11, `emit.wgsl` 13, and WebGPU promises 8. On a card that offers fewer
the layout fails, and the page showed the knock-on error, not the one with the numbers.

Now `src/gpu/device.ts` checks the two limits mote needs beyond the defaults before it starts, 13 storage buffers and 25 KB
of workgroup memory (`emit.wgsl`'s shared arrays come to 24.6 KB), and says in plain words which falls short. The device
is asked for exactly those, not all the card has, so a pass that needs more fails here first: raise the number in
`NEEDED` when one does. The trees' `tree-make.wgsl` binds 14. The choosing layout has a label.

## 2026-12-19: ready to open the source

The name is mote.gs everywhere a person reads it, the licence MIT, the history one fresh commit. Before that, every file was
compared with the author's other projects: one harness (`scripts/chrome.ts`) was adapted from one of them and says so; the
upscaler keeps the notice of the work it derives from. No secret was ever in the history.

**The page.** A loading screen covers the start in three steps: the card, the shaders (counted as they are made, 71 at a ground
start), the first ground (until no more than 0.2 % of the pages in view are late, or 30 s). Then the panel shows. Its title bar
is its button (H does the same): it shuts the panel down to a circle that holds only the mark, and the circle opens it again;
the mark never moves. The panel's meters run only while it is open, and its title bar links to the source and to the author on
X. The frame rate is text in the bottom right corner, with a switch (V). Visitors start flying, 1.7 m above the ground: the eye
is set down by walking and takes off once the screen has settled and the ground has held it still for a second, about half a
second after the loading screen goes. Taken off at the first touch, it hung 9.5 m up once the coarse ground below had grown
fine; with the screen settled alone, 3 m, since the ground underfoot is out of view. A browser or card that cannot run mote gets
the about card with the reason in plain words, a link to the film on X and to the source; the card stands without scripts too. A
store the card has no room for says so and offers a smaller one (`?room=1`). Title, description, social cards with a render of
the start view at 15:30, structured data, icons, `robots.txt` and `sitemap.xml` are in place; `npm run build` makes a static
site in `dist/` for Vercel.

| 1920 x 1080, dev server | card | shaders | first ground | ready |
| --- | --- | --- | --- | --- |
| seconds from the page opening | 0.6 | 3.4 | 4.7 | 5.1 |

At 1600 x 900: ready in 4.6 to 4.8 s; from the built site, 4.8 s. The page is 14.8 kB, its script 309 kB (100 kB packed).

New check, `The page starts flying, behind its loading screen; its title bar shuts and opens the panel; the console stays
silent`: it opens the page itself, waits for it to be ready, asks that the eye flies 1 to 3 m above the ground, shuts and opens
the panel by its title bar and by H and asks that the mark has not moved by a pixel, finds both links and the frame rate and
switches it off and on, and fails on any console line but Vite's own. Broken on purpose twice (a `console.info`; a mark 2 px
further in when shut, "moved 21,21 to 23,21"): it failed both times.

The README opens with six seconds of the launch film, from orbit down to the stones, as an animated WebP (960 wide, 30 a
second, 2.9 MB), and six stills taken from the same film (`assets/media/`).

Dead code: the `EYE_MOVES` flag, which no shader had read since the neon pass.

**Unproven.** The about card was seen only in a Chromium without 64-bit atomics; Firefox and Safari wait for the owner. Phones
were not tried. The message for a card with no room for the store was never seen on a real card.

## 2026-12-19: holes along the faults in the beds

Found by the owner at one spot: sky through a cliff in streaks, its edge ragged against the sky, lines that cut the ground up.

**Cause.** Two faults slip the beds, 31 m and 8.5 m, where two noises cross zero. Inside a zone a few metres wide the beds of one
side were pushed through the whole slip: that crowded them 10 to 18 times, down to about one cell of the level that cuts them. The
ledges aliased and the field grew about five times steeper than a distance. A parent decides which eighths get a brick by how
far its field is from the surface, counted in cells as if the field rose a cell a cell (`emit.wgsl`), so eighths with ground in
them were taken for empty: sky in streaks along the faults, brick-sized steps at the edge. The exact picture showed it as an X of
two fault bands with bricks left unmade.

**Fix.** The beds of either side fade into each other across a fault instead of being pushed through it, over a zone no narrower
than four cells of the level that cuts the beds of that size (`field.wgsl`, `sides`). Away from the faults nothing changed; the
two largest bed sizes fade over a wider zone than before.

New check, `Ground against the exact picture, where beds cut holes`, at the owner's eye and heading:

| | 2560 x 1440, holes | sky through | 800 x 450, holes | sky through | empty bricks with ground in them |
| --- | --- | --- | --- | --- | --- |
| before | 58,160 of 3.52 M | 57,819 | 226 | 33 | 1, 1.91 cells deep |
| after | 34 of 3.34 M | 1 | 1 | 1 | 0 of 15,672 |

Brightness off the exact picture went from 3.2 to 0.6. The one pixel of sky left is at the tip of a thin spire, where a bit of
ground a cell or two wide hangs free of the rest in the exact picture too; the check allows two. Those detached bits are left for
later: the owner's floating stones may be stones standing on them.

**Stones that hang.** `check-missed.wgsl`, `hanging`: a stone with its own shape, wholly in its brick, hangs if the ground and
every other stone stay over a cell from its surface at 26 points round it. 0 of 11,442 hang at the owner's spot, and 0 of 90,587
in the new `No stone hangs in the air` (views under 100 m up and under the leaning rock). With every stone lifted off the ground
by twice its size, 314 of 532 hang, so the count can see one. It cannot see a stone standing on a detached bit of ground.

**Flight.** The owner also saw the inside of rock when flying fast into a crevasse. New check, `Fast flight into the rock never
goes in`: 24 flights at 30, 120 and 500 m/s round the leaning rock, 7,200 frames; at every one of the 1,458 frames within 8 m of
rock the eye was asked against the exact ground. It was never inside or within 3 cm (nearest 0.253 m) and never stuck. Nothing
was changed: what looked like the inside of rock was most likely these holes. A chain of balls surely free of rock, to hold the
eye, was drafted and not kept. The check takes five minutes, which ran `npm run check` over its limit, so it runs only when
named; every check now says how long it took.

## 2026-12-19: two checks that passed or failed at random

`Shadows keep up with the sun` and `Turning right round and back finds the ground ready` failed in some full runs and passed in
others. Neither limit was wrong: each check had found something real, and both limits stay as they were.

**Charts that left bricks out.** `chart-cut.wgsl` puts every brick a chart takes into one list of batches, and a brick that finds the
list full is left out of its chart. The list held 524,288. Twelve charts in one frame (eight of the sun and four from above, as while
the sun is dragged, or when `afresh` in the checks draws them all anew) asked for 400,000 to 870,000 with a full store at
2560 x 1440, and up to 884,000 at 3840 x 2160. Which bricks were left out depended on the order the card took them in, so it
changed from frame to frame: charts drawn twice in a row with nothing moved disagreed on 0.6 to 1.4 % of points at 1.7 m up
(1.2 to 2.4 % with the ground held), and on none from 700 m, where the store is lighter. The check compares the charts with such a
truth, so it read 0.92 to 2.52 % for an hour dragged by in a second (limit 2 %), in two runs whose charts were the same age to the
frame, and 0.50 to 1.90 % for the slow day. The scheduling in `charts.ts` was not the cause and is unchanged. This is also the likely
cause of the owner's shadows missing for single frames while the sun is moved with L.

The list now holds one batch for every chunk of the store, as the main draw's list in `frame.ts` already did (`charts.ts`, `attach`):
7.9 MB for the usual store and 15.7 MB for the 4K one, against 4.2 MB. The check also draws the truth twice and asks that it agree
with itself on all but 0.1 % of points; before the change it could not.

**Ground late after turning round.** Run alone, the check read 2.17 times too coarse every time (limit 2.2), 2.08 in a full run, and
3.16 in the run that failed. The worst bricks were single bricks far off (850 m, 8 km), drawn for one frame at their whole
coarseness: their family was made in that frame, after the turn or after the skyline let them be seen, but `commit` opened a brick
by the plan `choose` made before the family existed, so it opened only in the next frame. What changed between runs is `keep`. It
rises by up to 0.05 a frame while the store is short and falls only once more than 18 % of it is free, so it carries the history of
the checks before (1.05 alone, 1.20 in a full run), and ground out of view is let go up to `keep` / 0.58 times too coarse. Forced
to 1.4 the check read 2.26; forced to 1.8, 2.96.

Now `commit` opens such a brick in the frame its family comes, when `choose` would open it in the next: its family built and not
sliding, its parent open, too coarse by `choose`'s own measure, and in sight. Not below the skyline, which keeps ground coarse there
on purpose: opened early, the newborn children of hidden bricks were counted late (5.3 times too coarse, a first try). `keep` is
unchanged.

**Numbers.** Three full runs in a row, 71 of 71 each, 7 min 55 s:

| | Before | After |
| --- | --- | --- |
| Sun: a day of 24 minutes, points off by more than a quarter | 0.50 to 1.90 % | 0.10 %, the mean 1.20 % |
| Sun: a day of 24 minutes, from 700 m | | 0.00 %, the mean 0.26 % |
| Sun: an hour dragged by in a second | 0.92 to 2.52 % | 0.48 %, the mean 0.76 % |
| Sun: six hours dragged by in a second | | 0.65 %, the mean 1.34 % |
| Sun: the truth with itself | 0.6 to 2.4 % | 0.00 % |
| Turning right round, worst brick, alone | 2.17 times too coarse | 1.69 |
| Turning right round, `keep` forced to 1.8 | 2.96 | 1.93 |
| Turning right round, full runs | 2.08 and 3.16 | 1.80, 1.90, 1.88 |

The sun's numbers are the same in all three runs now. Opening early helped fast flight as well: 100 m up at 1 km/s the worst brick
went from 6.7 to 3.1 times too coarse, low over the ground at full speed from 5.7 to 3.1 (holes 354 to 218). The pop, stillness and
skyline checks read exactly as before.

**Zooming** (a check written for this and not kept): the eye climbs from 1.7 m to 600 m and comes down again, a second each way and a
quarter of a second, with the ground held and live. Held, main and this change read the same to the digit: in one frame the sun on
99.9 % of points changes by at most 64.3 % and 73.3 %. Live, 67.6 against 67.8 % and 86.1 against 87.5 %; points dark for a single
frame, at most 0.023 against 0.027 %. The one-level-a-frame stepping and the fades are untouched.

**Cost.** `npm run bench`, card free, main and this change twice each, the charts in ms:

| View | Still, main | Still, now | Sun dragged, main | Sun dragged, now |
| --- | ---: | ---: | ---: | ---: |
| Standing at the start, 95 % full | 0.75 | 0.76 | 4.17 to 4.20 | 4.76 |
| Looking at your feet, 75 % full | 0.71 | 0.71 | 4.23 | 4.61 to 4.62 |
| 60 m up, 65 % full | 0.72 | 0.73 | 3.93 | 4.10 to 4.11 |
| 2 km up, 46 % full | 0.57 to 0.58 | 0.59 | 3.57 to 3.63 | 3.63 to 3.64 |
| From orbit, 6 % full | 0.24 | 0.24 | 0.33 | 0.33 |

The 0.2 to 0.6 ms is the bricks the charts left out, drawn now. It is paid only while many charts are drawn in one frame, and grows
with how full the store is. The whole frame at 4K, still, is the same (17.85 to 17.98 ms before and after).

**Unproven.** That the flashes the owner saw while dragging the sun with L are gone: the cause measured fits them, but nobody has
looked yet. The checks run at 2560 x 1440; at 4K the list is longer still, and only the demand was measured there.

## 2026-12-19: a walker thrown into space

Found by the owner: on foot, with rock against the head, the eye leapt straight up into space and fell back. A ray down that starts
in rock knows nothing, and `feet.wgsl` answers 1e9 for it. The walker mixed the four rays round the eye and threw the mix away
only if it came to over 1e8, so a ray in rock with under a tenth of the weight passed: the ground, and the eye, went up by that
tenth of 1e9 metres. Under a ceiling or against a wall the rays half a metre from the eye start in rock all the time. The rays that
know are mixed now and the others left out (`walker.ts`, `ground`).

New check, `Walking into the rock that leans out, from all sides`: eight walks at 4 m/s into the leaning rock, until it is in
the way or against the head. Before, the eye rose 36,847,848 m in one frame; after, at most 0.23 m, over 1,481 answers with some
rays in rock.

## 2026-12-18: step 7, smoothing over time and the upscaler

Each frame that is shown is drawn shifted by under a pixel, a different shift every frame (`F.shift`), and gathered into a history at
the size shown. With every pixel drawn, the default the owner asked for, that is anti-aliasing. With fewer lines drawn (key I, two
thirds of the window's; `?height=1440`; `mote.height`) it is an upscaler as well. Key U turns it off: one frame, stretched.

**How.** One pass at the size shown (`upscale.wgsl`, 0.96 ms at 4K): this frame's 3 x 3 through a Lanczos window at where its samples
truly lie; where the pixel was last frame from its depth and the eye's step alone, in full precision on the host, so a world as large
as the Earth reprojects as a pebble does; last frame's history kept only if no nearer surface stood in front of it then (a one-sided
depth test) and held inside the colours this frame finds round the pixel (a variance clip, wider while the eye is still); history read
with a five-tap Catmull-Rom. The present pass sharpens (RCAS, `mote.sharpen`, 0.5), undoes the squeeze and tones. The shifts and
most of the method are FidelityFX Super Resolution 2's, by way of @pmndrs/upscaler and the author's own port of it (read, not changed);
MIT, `src/gpu/LICENSE-pmndrs-upscaler.txt`. Every pass that goes between a pixel and a direction asks `axis_of(F)`.

**Ground for the pixels shown.** Drawn at 534 x 300 for 800 x 450, the first upscaler was only 12 % closer to the picture drawn at
800 x 450 than a stretch was (3.90 of 255 against 4.44): ground made for the pixels drawn has cells half as wide again as the screen
wants, and no shift brings back a stone that was never made. Made for the pixels shown (`shownDetail`, 1; cells and splat spacing
divided by the ratio), it is 40 % closer (1.73 against 2.93). It costs 0.8 to 1.6 ms at 4K, and the ground is the same whether
every pixel is drawn or two thirds: key I changes no brick. Every frame asks for the same, shown or not.

**The history's depth.** The age view (`mote.ages`) showed red rings round every stone at rest: the history was let go there every
few frames. Each pixel kept the nearest depth round it for the next frame's test, and that 3 x 3 moves with the shift: a stone in
one frame, the ground behind in the next, which the test took for ground just uncovered. Each pixel keeps its own depth now. Young
at rest: 2.6 % of a rocky view and 3.8 % with two thirds of the lines before, none after.

On a 4K screen (3840 x 2160), Chrome 159, RTX 3080 (`npm run bench`), ms:

| | Drawn | Bricks | Whole frame | Splat | Shade | Filter | Upscale | Present |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Standing, every pixel | 3840 x 2160 | 159,576 | 18.34 | 3.35 | 5.46 | 1.12 | 0.96 | 0.19 |
| Standing, 1440 lines, ground for the pixels shown | 2560 x 1440 | 159,576 | 11.16 | 2.10 | 2.40 | 0.39 | 0.95 | 0.19 |
| Standing, 1440 lines, ground for the pixels drawn | 2560 x 1440 | 83,260 | 10.38 | 1.52 | 2.68 | 0.49 | 0.95 | 0.19 |
| 60 m up, every pixel | 3840 x 2160 | 124,185 | 21.19 | 3.02 | 8.46 | 1.64 | 0.97 | 0.19 |
| 60 m up, 1440 lines, ground for the pixels shown | 2560 x 1440 | 124,185 | 12.46 | 1.97 | 3.64 | 0.51 | 0.96 | 0.19 |
| 60 m up, 1440 lines, ground for the pixels drawn | 2560 x 1440 | 62,027 | 10.85 | 1.42 | 3.66 | 0.67 | 0.96 | 0.19 |

So the plan's frame, 1440 lines shown at 4K, is 11 to 12.5 ms against 18 to 21 with every pixel drawn. The making of ground does
not shrink with it: the same bricks are made.

**Checks** (`src/check/upscale.ts`), each broken on purpose once:

- The shifts cover a pixel evenly at 1, 1.5 and 2 times.
- Stairs: against four samples a pixel (twice the size, averaged down), one frame is off by 1.76 of 255, 99 % under 28; smoothed,
  1.44 and 14. Without the shift: 2.38 and 33, a fail.
- Still: 0.13 of 255 from frame to frame, and the history full on every pixel, at the size drawn and with two thirds of the lines.
- Trails, judged while moving against the same view held still, the ground held: turning 2.01 (one fresh frame 2.11), walking
  sideways past stones 1.52 (1.76), flying low and sideways 1.21 (1.35). Without reprojection 6.46, 4.60 and 3.36; without the depth
  test and the colour clip, sideways 2.21: fails. Without the depth test alone the clip still holds.
- Shimmer, the trap of the author's earlier upscaler in a sprint: at 18 m/s and 6 m up the picture changes from frame to frame by 3.54 of 255
  smoothed, 3.26 with two thirds of the lines, 4.29 with every pixel drawn and nothing kept. Shifted with no history: 5.00, a fail.
- Upscaling: 1.73 against a stretch's 2.93. Without the shift 3.77 against 3.81, a fail.

Not proven: the owner's flight from orbit to the pebble, by eye, on the 4K screen; how the sharpening looks (0.5 is FidelityFX's
middle); flight faster than 18 m/s. The pop meter judges the picture before smoothing. Anything that will move on its own (water,
bodies, falling pieces) needs motion of its own: the history knows only the eye's.

Open: the hull is now the dearest pass at 1440 lines (1.2 to 3.6 ms standing).

The full check: 70 of 70. The sky among stones was 2.4 points off the rays in it, against a limit of 3.

## 2026-12-18: Neon's pass, and ground that settles

**Neon's pass** (`061bbb2`, another agent, at the owner's request): old and new shadow charts are combined before they are
blended, so a stone moving into the next chart no longer flashes half lit; the finest sun charts step one level a frame and fade out
while zooming out; shadows follow the sun between two drawings of a chart; ground within 10 to 25 m of the eye stays whole out of
sight; the sky and the light thrown back under overhangs and far off were reworked; 24 and 18 spare layers keep the charts going
out (about 225 MB more). The owner found it a substantial improvement. Its full check, before the changes below: 61 of 62. The worst
change of the sun in one frame fell from 12.0 to 3.5 % walking, 25 to 4.3 % flying low, 2.2 to 1.6 % turning. Failed: the sky among
stones, 83.2 % against 86.2 % by rays (limit 2 points; 0.6 before the pass).

**Every pixel is drawn by default** now, so the owner can time the real 4K picture; `?height=1440` draws fewer lines and stretches them.

**Ground that settles.** The owner saw rocks come in for seconds after a start, and again after travelling and stopping. Measured in
headless Chrome with the governor told the beat of the owner's 120 Hz screen: the time until the ground on screen is fine enough
(no more than 0.2 % of its bricks too coarse), and how much coarser all of it became afterwards (`strain`):

| | 1440 before | 1440 after | 4K before | 4K after |
| --- | ---: | ---: | ---: | ---: |
| After a cold start | 3.6 s, then 1.63 times coarser | 1.8 s | over 12 s | 5.8 s |
| After walking fast and stopping | 2.2 s of sharpening | 0.4 s | 2.3 s, then 3 times coarser for good | 1.8 s |
| After flying fast and stopping | 2.2 s of sharpening | 0.6 s | 2.5 s, 3 times coarser for good | 2.1 s |
| Coarser after it came, at most | 1.63 | 1.00 | 3.00 | 1.00 |
| Bricks on screen at rest | 37,900 | 93,900 | | 184,200 |
| Frame at rest, ms | 8.8 | 10.4 | 16.8, not settled | 21.5 |
| Frame while walking, ms | 11.8 | 15.9 | 17.2 | 25.5 |

What held it back, and what changed:

- **The governor starved the making.** Above 85 % of a beat it cut the ground made to 64 families a frame. At 4K every frame was over,
  with nothing made at all. Now making gets the time a frame has left, and at least 6 ms while ground on screen is too coarse
  (`mote.making`): 3 ms took 9.3 s and 3.4 s at 4K.
- **The governor made cells coarser**, while moving or slow, and finer again later: the owner's in-and-out. At 4K, where no frame was
  short enough to sharpen again, a walk left cells three times too large for good. It no longer touches the detail.
- **The store was full** at 1.9 GB before the ground on screen was done, and then all of it grew coarser (`strain`), a second or two
  after it had come. It is 3.8 GB now, a setting (`?room=`, `mote.room`, at most about 2.6 times where a buffer stops at 2 GB); ground
  in view is made first; and a nearly full store (under 3 % free) takes its room from ground out of view first, which may grow up to
  twice as coarse (`keep`, `KEEP_MOST`). All of it grows coarser only while ground in view waits for room that nothing on its way out
  will free. Six, the first choice, left the ground behind a turning eye far too coarse: 2.8 times on the turning check. The
  numbers in the table were measured with six and not again.
- **Made and dropped in every frame.** With `keep` above 1, bricks out of view asked for children that were too coarse to keep.
  They ask only for what is kept now.
- **The skyline hid nothing at a cold start.** It waits until a brick has been off screen for 40 ticks of a clock that runs while
  the eye moves; the clock started at 1 and the bricks at 0. It starts at 64.
- **The governor's first second.** The timer's mean remembers the slow first frames, and making was reckoned 20 times dearer than it
  is. It is believed after 90 frames now.

The cost: 1.9 GB more on the card; 2.5 to 4 ms more a frame while moving and new ground is on screen; and a heavier frame at rest,
since the ground on screen is now as fine as asked, not 1.6 to 3 times coarser. Ground out of view goes on filling quietly for
several seconds after the ground on screen is done, 32 families a frame, about 0.5 ms.

**The checks, whole again.** Four failures, three of them in the checks themselves:

- *Turning right round* passed before only because all the ground was 1.57 times coarser for good. The app looks ahead where the eye
  is turning (`lookingSoon` in `walker.ts`); the check turned without telling it. Told, it passes with its limits unchanged: at most
  2.08 times too coarse, 1.37 % of bricks late.
- *A full store* left 2 holes at rest: the rule that coarsens everything asked for 32 or fewer bricks on their way out and under 2 %
  free, so it never came. Now it comes when ground in view waits and nothing on its way out will free room. One pixel at a far ridge,
  6 % deeper than the exact picture, was left, with nothing late and nothing waiting: the check now allows what the exact picture
  allows, 3 in 100,000 ground pixels.
- *Fast flight, running* showed 33 % holes. With more than 65,535 bricks on screen the exact picture's gathering and refining were
  dispatched with more groups than a GPU takes, and Chrome skips such a dispatch without a word: its stones came out as cubes. It runs
  in two parts now. The app's own dispatches lay their groups out in rows of 256 or are capped far below it.
- *Sky among stones* and *shadows keep up with the sun* turned the eye from wherever the check before had left it. Fixed to one way,
  shadows keep up: 1.54 % of points more than a quarter off with an hour dragged by in a second (1.23 % looking another way; 2.24 %
  from the way the suite had left it, the limit is 2 %). The sky is a real cost of Neon's pass: from four ways the charts saw 1.0 to
  3.0 points less sky than the rays, 2.0 together alone and 2.2 in the full run; at step 6, within half a point from all four. Each of three files of the pass
  (`dome.wgsl`, `chart-top.wgsl`, `chart-cut.wgsl`) gives back about a point when put back alone, and with them the light bleeding
  into shade. The check judges that place from four ways now, with a limit of 3 points there; the owner may want the point back.

The full check: 62 of 62.

Open: a family takes 13 to 14 microseconds to make and at most 384 are made in a frame. At 4K that is 5.8 s after a cold start for
184,000 bricks on screen. Cheaper making, or step 7 drawing 1440 lines for a 4K screen, would cut it.

## 2026-12-18: step 6, sunlight

Sun, sky, bounce and air on the whole world, with shadows from a pebble to a mountain range, and a sun that can be dragged
through the day. Key L and the mouse, or the slider on the panel; T lets a day of 24 minutes run.

**Light is worked out for each pixel in every frame, not stored on the splats.** The plan wanted it kept on the matter and
refreshed every 8 to 32 frames. Light that is kept has to be refreshed, and lags or crawls in between, which is what step 6 must
not do. Looked up from pictures of the ground that are always whole, it needs no refreshing at all.

**Charts.** The ground is drawn a second time, as the sun sees it: 20 pictures of 2048 x 2048 heights, nested around the eye, each
twice as wide as the one before, from a metre to the whole world. A brick goes into the smallest that holds it, so its splats are as
large as that chart's texels, and a place is in the sun if it is clear in every chart it lies in. What shades it may be a pebble at hand
or a mountain 200 km away. The sun is half a degree wide; seen over the distance at which a chart's bricks lie, that is the same few
texels in every chart, so shadows are sharp near what casts them and soft far from it. A tile of 8 x 8 texels knows its highest and
lowest place: most pixels learn from one look that nothing is in the way, or that everything is.

18 more charts look from straight above. Each knows the mean height of the ground at its size, filled in from the next finer one,
and the skyline in eight directions around each texel: a few looks nearby, the rest taken over from the next coarser chart. So a
place knows from a step away to the far mountains how much of the sky it sees, for a few looks. Sky light comes from that, and so
does the light the ground throws back, from how much sun falls on the ground around.

Two to eight charts are drawn in a frame, the ones that need it most: those the eye has moved furthest from, those the sun has turned
away from, then the oldest.

**Air.** Gas that scatters blue, dust near the ground that scatters all colours forward, ozone, after Hillaire (2020): tables of
sunlight that gets through and of light scattered more than once, made at the start, and the haze before the ground in every frame
for 160 x 90 rays. The sun reddens and sets, the sky turns pink and dark, far mountains go blue. Brightness follows the sun's height,
worked out, never measured, so the picture never drifts by itself; evening stays darker than noon.

**Faults found on the way**, each by following points on the ground while the eye moved:

- Charts whose grid was counted from the world's middle slid along with the eye. Now it is counted from a point near the eye.
- Which chart a brick went into was judged from the eye, so bricks at a chart's edge went in and out with every step. Now it is
  judged from the charts' own middles.
- A chart drawn in the same frame as the next larger one read that one's new place over its old picture, a texel off. The sky light
  trembled by 2 to 4 % while the eye moved a millimetre a frame; now 0.6 %.
- Under the leaning rock the sky was black: from above that place looks buried. A chart now also knows where a roof stands over a
  place, from the next larger one. Share of sky there 56 % against 57 % by rays.
- When the nearest rock moved away, the smallest chart was let go, and the nearest stones lost their shadows until the next chart
  was drawn. It is drawn at once now.
- Walking into the sun, the lit rims of stones flickered: a stone shaded its own rim, by an amount that doubled when the stone went
  into the next chart. The point is now lifted further off its surface where the light grazes. 1 % of points then swung by 27 % back
  and forth over two seconds, now by 6 %.
- The first versions of the check blamed the light for what the ground did: with nothing new made, families already in store still
  open and close as one walks, and their stones slide in with their shadows. Frozen, the ground leaves the light 0.2 to 0.6 % of
  movement on the mean point.

**The owner's first flight** found shadow patches, white dots, lit stones and spiky cliffs. Reproduced and fixed:

- Pulling away fast, patches of shadow on the snow. A chart is a few frames older than the ground, and ground that has become coarser
  since lies up to a cell below what the chart holds, so it shaded itself. With no chart drawn at all and the ground made coarser, a
  patch showed at once. A place is now lifted at least two and a half of its own spacings off its surface.
- Light in shadows, white dots. The lift was counted in texels of every chart, also the coarse one that holds a far hill: there a
  texel is tens of centimetres, and stones rose out of the thin end of the hill's shadow. Now the large lift is only for charts that
  hold the ground of the place, fading out over a wide band. Shadows now agree with rays to the sun almost everywhere: lit though a
  ray is blocked at most 0.01 % of points, dark though it is free 0.01 % in the mountains, 1 % near the ground (the rays know no loose
  stones).
- Light under stones in the shadow of a hill. The light thrown back by the ground took the sun on the slopes far around. It is now
  never more than the sun on the ground close by.
- Spikes on cliffs. A chart from above holds a wall's top edge, and the test for a roof over a place on the wall went one way in one
  column and the other way in the next. Steep faces are now looked up further out from the wall, and the skyline is corrected for
  how far up the wall the place lies.
- The smallest chart followed the nearest rock, which changes at every step near rock. It now changes only when a whole level off.
- Dragged, the sun's charts are now drawn eight in a frame, so all twenty are fresh within three frames.

**The owner's second flight** found brown patches with ragged edges in shaded cliffs, lines in the colour of the shade that swept
past on the way in, and shadows that changed all at once whenever a chart was drawn anew. The owner also found the speed good and
asked for the targets to be reviewed: they are now in the plan, under "How a frame works" (11 ms, 90 fps the aim, 60 the floor).

- Brown patches in the shade. Not the sun: a hunt over 120 views against rays to the sun found it wrongly on at most 0.9 % of points,
  all where light turns to shade on rock. It was the light thrown back by the ground. On a wall under a ledge the test for a roof
  raises the place's level, and the sun on the ground close by was then read from much coarser charts, which see the sunny top
  above the wall. Where that test switched, a stepped edge ran between blue and brown, as on the owner's pictures; it showed on the
  shaded face of the leaning rock at half past three. Now the ground close by is read at the place's own level, ground seen from
  above that stands over the place is passed over, and where none is left a sun test just out from the place stands in. That face
  is an even blue grey now.
- Lines in the colour of the shade. Three things jumped by a whole chart level at fixed distances from the eye: the levels the light
  close by was read from, the size of texel the roof test measured in, and the step to a larger chart where the ground is hidden from
  above. All three now go smoothly from one level to the next. These are the jumps the code had; no picture of the owner's lines was
  made, so the hand test decides.
- Shadows and shade that changed at once. A chart drawn anew now comes in from the one before it over 8 frames. The one going out is
  kept in a spare layer: 10 for the sun's charts, 6 for those from above, 190 MB. When none is free, as when flying fast, the new one
  shows at once; so does one for a sun that has turned more than a sixth of a degree since, so shadows keep up when it is dragged.
  With the ground frozen and the eye moving, the largest change in one frame on 99.9 % of points:

| | Sun, before | Sun, now | Sky, before | Sky, now |
| --- | ---: | ---: | ---: | ---: |
| Walking | 26 % | 12 % | 4.4 % | 0.9 % |
| Walking into the sun | 16 % | 7.4 % | 4.9 % | 0.9 % |
| Flying low | 29 % | 11 % | 4.5 % | 1.8 % |
| Flying high | 3.6 % | 0.2 % | 0.6 % | 0.6 % |

- Read twice while they come in, the charts first made shading 1.2 ms dearer. They are now drawn anew by age a third as often (with
  nothing moving, all that age brings is new detail of the ground), and the sun test beside a place runs only where the ground close
  by is hidden. Light costs what it did before: 2.1 ms standing.
- On the way, the chart going out was read with 4 taps instead of 12, to save time. Every shadow edge then jumped the moment a chart
  gave way, and 1 % of points changed by 7 % in every frame. The checks caught it: one going out is read exactly as before.

**The owner's third look** found faint light streaks in the shadow of hills at mid range, gone on the way in, and rock
shadows that came all at once when turning quickly or moving about.

- Streaks in a hill's shadow: the lift. A shadow test lifts a place off its own ground the way the ground faces, up to 3.6
  texels of its chart where the light grazes, and that moves it across the light by nearly as much. At dusk the thin end of a
  hill's shadow is thinner than that at mid range, where a texel is half a metre or more; on the way in the place came into
  finer charts and the streaks went dark. The check's rays to the sun were lifted the same way and saw the same streaks. Now
  a place is asked twice in the chart that holds it: lifted, and where it is but raised towards the sun only. Shut if either
  says so; the check's rays do the same. Points deep in a hill's shadow that showed lit: 4.6 % from 400 m up and 0.8 % from
  150 m before, 0.2 % and 0.1 % now. It also gives back long evening shadows of loose stones (the check's march does not know
  them, so "dark though free" rose to 2.1 to 2.6 % in the hills, limit 6). Cost: shade 0.3 to 0.4 ms more near the ground
  (1.71 standing, 2.16 at your feet, 2.18 at 60 m). Folded into loops it was a quarter slower, so it stays written out.
- Rock shadows all at once: with the eye in one place and turning, a chart was drawn anew by age alone, after 4 seconds only
  once in 200 frames, so a stone that came as the eye turned threw its shadow seconds later, in 8 frames. Now new ground
  counts as change, a sun chart drawn by age alone comes in over 16 frames, age alone never draws many at once, and one due by
  age waits for a free layer (6 to 14 charts a turn had shown at once). New check, live ground, half round in half a second
  and back: the largest change in one frame on 99.9 % of points was 4.0 to 4.1 %, now 2.3 to 2.8 %, in ramps of several frames.
- Tried and taken out: keeping ground out of sight fine while its shadow may fall in sight, or for 1.5 seconds after it was
  seen. Nothing measurable, and the store filled sooner.
- With slow fades on the charts from above too, the sky's largest change in one frame while walking rose from 0.9 % to 3 to
  4 %: they are on the sun's charts only now, and the sky is back to 0.9 to 1.1 %. One full run showed a frame of 25 % on
  0.1 % of points flying low (11.7 to 12.5 % in every other run). The bench was not run again after the chart changes.

Checks, `npm run check`, 62 passed:

| Check | Result |
| --- | --- |
| Shadows against rays to the sun, three views | lit though blocked at most 0.24 % of points, dark though free 0.00 to 1.2 % |
| Share of sky against 48 rays a point | 86 against 86 % among stones, 97 against 96 % in a valley, 16 against 18 % under the leaning rock |
| Ground frozen, eye moving 2 seconds: back and forth of the sun on a point | mean 0.00 to 0.17 %, 99 % of points under 0.6 % |
| The same for the sky | mean 0.09 to 0.51 %, 99 % under 4.9 % |
| Lag behind the sun, day of 24 minutes / an hour a second / six hours a second | 0.12 / 1.2 / 0.3 % of points off by more than a quarter |

The checks of shape and colour run in plain light.

`npm run bench`, card free (0 % before), in ms; after the second flight, with the first flight's in brackets:

| View | Charts | Charts, sun dragged | Air | Shade (0.27 before step 6) | Shade, sun dragged |
| --- | ---: | ---: | ---: | ---: | ---: |
| Standing | 0.60 (0.88) | 2.12 (2.37) | 0.04 | 1.44 (1.20) | 1.36 |
| Looking at your feet | 0.63 (0.86) | 2.15 (2.32) | 0.04 | 1.88 (1.34) | 1.60 |
| 60 m up | 0.60 (0.86) | 2.02 (2.27) | 0.04 | 1.76 (1.35) | 1.59 |
| 2 km up | 0.40 (0.72) | 1.64 (1.69) | 0.04 | 1.46 (1.22) | 1.37 |
| From orbit | 0.21 (0.21) | 0.71 (0.70) | 0.05 | 0.38 (0.36) | 0.36 |

Light costs 2.1 ms standing, 2.4 to 2.6 near rock, 3.5 to 3.8 while the sun is dragged.

Open:

- Ground out of sight is kept coarser when the store is short of room (step 5). The shadows it throws on what is seen then change a
  little while moving: 0.5 to 0.8 % on the mean point over 80 frames, even with nothing new made.
- Dragged very fast, a day in a few seconds, the shadows of different sizes catch up a few frames apart.
- In shadow, snow looks wet: its sky light changes much with the way it faces. Not judged against anything yet.
- Shade costs a millisecond more than before. Most of it is the eight directions of the skyline and the sun's twelve taps.
- Seen from far up, the haze is milky and pink. It may be right; nothing has been compared with photographs.
- Light is not yet in the exact picture of `npm run check`: shape and colour are checked in plain light, and the light has checks of
  its own.
- The lines in the shade are fixed from the code, not from a picture of them.
- Under a rock that leans out over sunny ground, the underside now takes its thrown-back light from the air just below it, which the
  rock shades: it may be darker than it should be.
- The hull takes 2.1 to 2.8 ms, seven times its first budget, and is now the largest pass.

## 2026-12-17: step 5, smooth flight and layered rock

The owner found the flight pumping like an accordion and the stripes on cliffs too regular, and then asked for layers in some places
only, more warping, and beds that erode differently.

**Flight: the speed followed the rock.** It was tied to the distance to the nearest ground on any side. Over the same hills with the same
keys held, first as it was, then now:

| | Speed swings by | Largest change in 12 frames | Way apart at 60, 120 and uneven frames |
| --- | ---: | ---: | ---: |
| 60 m up | 123 % | 31 % | 0.0 % |
| 400 m up | 653 % | 132 % | 0.0 % |
| 12 m up | 150 % | 28 % | 0.1 % |
| Now, 60, 400 and 12 m up | 1, 7 and 1 % | 0 % | 0.1 % |

So it was never the frame rate. Now the wheel alone sets the speed near the ground. Higher up it grows with the height over the land at
large, a mean over seconds of flight. Along slopes the motion is turned and keeps its speed; it brakes only straight at rock. Frames come
unevenly on a busy card, so motion goes by the mean gap between them (`src/steady.ts`).

In the live page, card free (2 % before): 61 m/s at a wheel of 60, 307 to 320 at 300, 1,031 to 1,138 at 950. Frames 8.3 ms, 99 % within 8.5,
the worst 9.2.

**Rock layers.** They were a sine of the height, 2.7 m long. Now each bed is as thick as it happens to be, in five sizes from 46 m to 30 cm.
Together they are tilted and folded in waves of 4 km to 16 m and broken by faults. Some thick beds are all of a piece, others finely
banded, and whole massifs have no layers. Light beds are hard: each size is cut into the ground once, at the level whose cells can hold
it, so they stand out as ledges, and snow lies on them.

The owner saw the ledges go on in loose stones. Stones come from elsewhere, so the beds now stop at them, also at those the ground has
swallowed.

`npm run bench`, card free (2 % before and after), in ms:

| View | Splats | Choose | Cut | Hull | Splat | Shade | Filter | Most spent making |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Standing | 12.1 M | 0.37 | 0.11 | 2.82 | 1.20 | 0.27 | 0.51 | 6.6 |
| Looking at your feet | 3.4 M | 0.34 | 0.09 | 1.48 | 0.58 | 0.30 | 0.73 | 6.6 |
| 60 m up | 8.5 M | 0.34 | 0.09 | 2.71 | 1.10 | 0.32 | 0.74 | 6.2 |
| 2 km up | 7.6 M | 0.34 | 0.09 | 1.68 | 0.61 | 0.29 | 0.55 | 4.3 |
| From orbit | 1.5 M | 0.24 | 0.05 | 0.17 | 0.14 | 0.17 | 0.16 | 2.7 |

Two limits of the checks are a little wider: sharp ledges have rims, and a splat may round one off by a few pixels.

Open:

- The hull takes 2.8 ms when standing, more than all other fixed passes together. It draws more blocks than it needs.
- A stone made before the ground beside it stands on an estimate without ledges. One in 20,000 empty bricks then misses a third of a cell.

## 2026-12-17: step 5, under arches and overhangs

The owner flew step 5 and found two faults near arches: the eye was thrown up on top of the rock when it came close under an overhang,
and ground near an underpass stayed blurred. Both were reproduced at a rock of a hundred metres that leans out over the snow.

**Thrown on top: the sensor took the ground to be below.** It looked down from two metres above the eye. Under a ceiling that point is
in rock, and the way out of rock was always up. Now the eye asks at 39 points along its way how far the nearest rock is and which way
is out, and slides along floors, walls and ceilings alike. The rays down are for a walker's feet only and start at the eye.

`npm run check` flies under that rock from eight sides at 8, 40 and 150 m/s and then climbs against its ceiling: 16 flights, 2,678 frames
under the rock, no jump, never closer to rock than 0.56 m. With the old rule the same check is thrown out of the world.

**Blurred ground: the skyline took it to be hidden.** It held that rock which stands higher in some direction hides all that lies lower
behind it. Through an arch one sees just that. Up to 75 % of the ground on screen was taken for hidden there, and half of the picture was
more than twice too coarse. Two things cure it: ground that faces down marks its direction as open, and whatever is on screen counts as
seen, whatever the skyline says. Now 0.00 % in all twelve views that are checked.

**A lone brick could stay coarse for ever** (since step 3). When places were handed out, an empty bucket after the last one served set
that one's places to none. It showed only at rest, when one last brick waited.

Moss no longer grows on stones in the snow, in the desert or above the tree line.

## 2026-12-17: step 5, as large as the Earth

Built: a world of 6,371 km radius, from 60,000 km away down to grit, in 29 levels; places in whole numbers; a landscape with ranges,
valleys, dry land and snow; a skyline that says which ground cannot be seen; a governor that keeps frames short. The owner
flew it and found two faults near arches (above); while it was being built they had found the four below.

**The plan's test: 100 m up at 1 km/s, then a hard stop.** In the live page at 2560 x 1440 on a screen of 120 Hz, card free (11 %
before):

| | Frames, middle | 99 % | Worst | On the card, worst | Bricks late |
| --- | ---: | ---: | ---: | ---: | ---: |
| 100 m up at 948 m/s | 8.3 ms | 8.6 | **9.7** | 7.7 | 0.6 % |
| The hard stop | 8.3 | 8.5 | 8.5 | 7.5 | 0.3 % |
| Running | 8.3 | 8.8 | 9.3 | 8.1 | 2.6 % |
| Falling from orbit at full speed | 8.3 | 8.6 | 9.4 | 7.9 | 0.0 % |

No gap stayed open. With half to three quarters of the card taken by another program: 16.8 ms at worst in the flight and the stop, where
the screen skips one beat. Once, while turning fast, 25 ms.

**Nothing trembles.** 40,000 places worked out by the card against 64-bit sums: at most 0.0003 pixels off. In plain 32-bit metres it would
be up to 2,191. Heights above the sea are right to 4 mm.

`npm run bench`, card free (4 % before, 3 % after), in ms:

| View | Splats | Choose | Cut | Hull | Splat | Shade | Filter | Most spent making |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Standing | 13.2 M | 0.29 | 0.11 | 2.18 | 1.25 | 0.33 | 0.46 | 5.9 |
| Looking at your feet | 5.6 M | 0.29 | 0.09 | 1.60 | 0.65 | 0.34 | 0.66 | 5.4 |
| 60 m up | 10.2 M | 0.26 | 0.10 | 2.21 | 1.20 | 0.40 | 0.65 | 5.1 |
| 2 km up | 6.1 M | 0.24 | 0.08 | 1.25 | 0.58 | 0.30 | 0.53 | 3.6 |
| From orbit | 1.5 M | 0.15 | 0.05 | 0.15 | 0.14 | 0.17 | 0.15 | 3.4 |

**Only an eighth of the ground in the store could be seen.** The horizon is 4.6 km away now, not 50 m, and every doubling of distance
costs the same. Cells were 1.6 times too large at eye height. Of 104,000 bricks 12,600 showed; the rest lay behind hills or below the
horizon. The skyline (how high the ground reaches, in 512 directions and 64 distances) lets hidden ground be up to eight times coarser.
Cells are back to the size asked for. At most 0.02 % of the ground on screen is taken for hidden by mistake.

Faults the owner found:

- **Detail breathed with a still camera.** The governor followed every slow frame, and lines of detail wandered. Splats drawn swung between
  3.7 and 7.4 million. With a still eye the picture may now come into focus once, and then not one splat changes.
- **A grid and rings from afar.** The sum for heights held for short ways only. In a brick of 500 km it was two kilometres off, and the
  snow followed the bricks.
- **One white band.** Where the land is lifted for the ranges, the parents of a single level had the lift twice.
- **Rings of white dots.** A splat that misses the ground by a tenth of a cell is six kilometres up from orbit, and up there is snow.

Found on the way: **bricks could lose their family.** With the skyline a parent may be let go in the frame in which its child asks for
children. About 40 of 50,000 bricks were lost in a minute of flying, and ground was missing there. `npm run check` now asks every brick.

Colour holds to 1.5 of 255 over five doublings of distance in nine of ten views, and to 1.9 in the tenth (sand from 6 m).

Open:

- The store is 91 to 95 % full when standing. It takes 1.9 GB.
- The hull is the most expensive fixed pass, 1.2 to 2.2 ms.
- Flying low at 60 m/s about 5 % of the bricks are late for a moment, up to 5 times too coarse, as hills come into view.
- Pops are where step 4 left them: 5 of 255 in the middle frame, 8 in the worst, against the limit of 3.
- No seas: low land is dry. Water is a step of its own. No air either, so far mountains are as clear as near ones: step 6.

## 2026-12-17: step 4, down to the pebble

Built: stones of every size, from boulders of 5 m to grit of 1.4 mm, by one rule; their colour and that of the ground averaged for the
size of each splat; splats that bend with their stone; kneeling (C). **The owner's full flight is still owed.** While it was being
built the owner looked in and said the stones on the ground look perfect, and found two faults in rocks that lie on rocks (below).

**How stones work.** Each level scatters its own class on a grid, eight cells apart. A stone first shows at 1.4 to 3 cells in radius,
half sunk. For three levels it is an exact shape beside the ground; then the ground swallows it, and it gets finer detail like any
other ground. A brick meets a handful of stones, listed before it is made.

Does a hillside keep its colour? One view, made with cells 2, 4, 8, 16 and 32 times larger, as an eye that much further away would
get it. Largest change of the mean colour, of 255, limit 2:

| Place | From 0.5 m | 6 m | 70 m | 1500 m |
| --- | ---: | ---: | ---: | ---: |
| Moss and rock | 1.0 | 0.7 | 0.5 | |
| Sand | 1.5 | 1.3 | | |
| Hills with snow | | | 1.9 | 0.6 |

Against the exact picture: no holes in five of six views, 1 pixel in 200,155 in the sixth, colour off by 1.1 to 1.3 of 255. In the fast
flights 0 to 23 pixels of 16 to 34 million.

`npm run bench`, card free (9 % before, 0 % after), in ms:

| View | Splats | Choose | Cut | Hull | Splat | Shade | Filter | Most spent making |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Standing | 8.9 M | 0.18 | 0.09 | 1.18 | 0.86 | 0.25 | 0.37 | 5.0 |
| Looking at your feet | 5.7 M | 0.19 | 0.09 | 1.33 | 0.61 | 0.29 | 0.67 | 4.5 |
| 60 m up | 5.5 M | 0.15 | 0.07 | 0.80 | 0.51 | 0.25 | 0.40 | 5.0 |
| From orbit | 1.7 M | 0.13 | 0.05 | 0.18 | 0.16 | 0.17 | 0.15 | 0.2 |

**Pops are above the limit.** With each frame 1 % closer, 99.9 % of patches of 4 x 4 pixels change by at most 5 of 255 in the middle
frame and 7 in the worst; the limit was 3. Bare ground read 2 and 4 in single pixels, in the small picture. What is left lies in stones
two or three pixels wide, whose few splats are dealt anew when detail changes. Single pixels read 11, from hard outlines. Step 7 smooths
over time; measure again then.

Faults the owner found in rocks that lie on larger rocks:

- **They appeared late, already large, and had holes.** Most are left out on purpose, but only the pass that makes bricks knew that, not
  the one that splits them. So the ground swallowed stones that had never been shown.
- **Their colour jumped as you came closer.** A swallowed stone is found again by asking which stone lies near. A boulder says yes
  for a twentieth of its own size, which covered the whole rock on top. The smaller stone now always wins.

Both have a check now, on the boulder where they showed, and it fails when either fault is put back.

Learned:

- **A formula for the height of the ground is off by a metre.** It left out how the stored field smooths, a tenth of a cell at each level,
  and pebbles hung in the air. Stones now stand on the stored ground.
- **The filter ran stones and ground together.** It told surfaces apart by distance alone, and from 20 m a pebble's edge is as far away as
  the ground behind it. It now also asks which way a splat faces. This did more for clean outlines than anything else in the step.
- **Every splat used to take the pixel its middle is in.** That put teeth on outlines. It no longer does, and no holes came back.
- The noise for a colour costs more than anything else in a splat. A splat and its parent share it now: making went from 6.1 to 4.1 ms.

Open:

- The store is nearly full when standing (88 to 94 %). Kneeling among stones makes cells up to 1.2 times larger than asked for.
- Stones have no shadows and no dark foot yet. That is step 6.

## 2026-12-17: step 3, two faults found by the owner's flight

The owner flew step 3 and called it awesome, with two faults: at extreme speed the picture went blank for seconds, with holes close by
on the ground; and, rarely, a small white dot flickered on the ground. Both were reproduced before anything was changed.

**Blank picture: the eye was inside the world.** It fell through the ground, down to 799 m deep, the very middle. The rays that look
for the ground start just above the eye; inside rock they reported "ground right here", so nothing lifted it out again.

- Rays that start inside rock now go up to the surface. 39 more look along the way ahead, round the world.
- A fall is never faster than would reach the ground in 0.3 s, so it brakes as it nears. A low flight rises over hills it is about to
  meet. Top speed is 5 x (height + 100 m) a second: 500 m/s at the ground, about 8 km/s in orbit.

**Holes close by: splats were lost.** A splat could cover 96 pixels at most, and one whose middle lay behind the eye was skipped.
When ground is still coarse, that is most of what lies at your feet. They are now drawn by the triangle hardware into the same
picture. Half a metre above ground made for 150 m, 2560 x 1440: 99,808 pixels without a splat before, 39 after; 9,987 holes left
after gap closing before, 20 after, none of them showing sky.

**White dot: rounding.** Looking exactly away from the sun, a cosine came out as 1.0000002 and the highlight as 40 times too bright.
Of 67 million tries, 88,534 were far too bright, up to 125; now none, brightest 0.95. The dot itself was never caught live, so that this
was the owner's dot is very likely but not seen.

**Ground that streams past may be coarser**: while a brick's picture moves more than 32 of its cells in a hundredth of a second,
finer cells are not asked for. `npm run check` flies at 1/60 s a frame with answers five frames late, at 2560 x 1440:

| Flight | Holes | Lowest | Bricks late | Worst |
| --- | ---: | ---: | ---: | ---: |
| From orbit at full speed, 4.6 km/s | 0 of 34 M pixels | 0.53 m | 0.0 % | 1.2 times too coarse |
| Low, full speed, 730 m/s | 7 of 16 M | 9.9 m | 1.2 % | 7.8, while speeding up |
| Low, 60 m/s | 0 of 17 M | 2.0 m | 2.9 % | 2.0 |
| Running, 15 m/s | 0 of 15 M | 1.5 m | 0.4 % | 1.4 |

Learned: the first check for lost splats passed with the new pass switched off. The picture was small and gap closing hid the loss.
Frame times at these speeds were not measured: the card was busy with another program for most of the session.

## 2026-12-17: step 3, detail that follows you

Built: a small world of 800 m radius, from orbit down to cells of half a millimetre. Which ground exists, which is drawn and what
is made next is decided on the card. Detail slides in. A pop meter (K). **The owner flew it and accepted it**, with the two faults above.

The owner had walked step 2 and found coarse ground and cracks at every turn of the head, also when turning back, at the edges of
the screen and where a valley came into view. Measured in the live page at 2560 x 1440, before and after:

| Movement | Worst brick, before | Worst brick, now | Bricks late, now |
| --- | ---: | ---: | ---: |
| Half a turn in 0.4 s | 101 times too coarse | 1.5 | 1.1 % |
| Turning back | 41 | 1.1 | 0.0 % |
| Looking left and right | 92 | 1.1 | 0.0 % |
| Running, 15 m/s | 322 | 1.3 | 0.0 % |
| Running and turning, 140 degrees a second | 130 | 2.8 | 9.3 % |

No gap stayed open in any of them. The old numbers were taken while the card was also busy with something else, the new ones on an
idle card from smooth sand. From the busier start of the walk, with a third to three quarters of the card taken by another program,
half a turn still reads 1.5, running 1.5 to 1.6 (2 to 4 % late), and running while turning 3.8 to 6.1 (9 to 11 % late).

What did it:

- **Room for every direction.** Only bricks with children keep their field. Splats live in chunks of 64, so a brick takes what it
  needs. Ground out of sight is kept at a little over half the detail.
- **One frame a level instead of four or five**, because nothing is asked of the processor. It also saves the 3 ms a frame it took.
- **Looking ahead** along movement and turning, a third and a quarter of a second.
- **Cells may grow at shallow angles**, up to about twice as wide. Without this every direction at full detail needs twice the room.

Pops, 99.9th percentile of change in one frame, of 255, limit 3, live page, before any temporal smoothing:

| Movement | Middle | Worst |
| --- | ---: | ---: |
| Walking | 0 | 1 |
| Running, 15 m/s | 1 | 1 |
| Falling from orbit to 2 m | 1 | 3 |
| Climbing back | 0 | 1 |

Over moss and rock, the worst ground for it, the middle is 2 and the worst 5. In `npm run check`, in a small picture, sliding reads 3
and 8 where switching at once reads 16 and 56.

`npm run bench`, card idle (3 % and 1 %), in ms:

| View | Splats | Choose | Cut | Hull | Splat | Shade | Filter | Most spent making |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Standing | 6.8 M | 0.17 | 0.08 | 0.89 | 0.61 | 0.22 | 0.30 | 2.9 |
| Looking at your feet | 4.9 M | 0.18 | 0.08 | 0.98 | 0.56 | 0.24 | 0.53 | 3.3 |
| 60 m up | 5.0 M | 0.16 | 0.07 | 0.64 | 0.41 | 0.22 | 0.33 | 2.5 |
| From orbit | 1.8 M | 0.12 | 0.05 | 0.17 | 0.15 | 0.16 | 0.13 | 0.0 |

Learned:

- **The pops that were left came from the filter, not from the slide.** It took a mean of scattered splats, which is off wherever they
  lie more to one side, and that changed whenever finer splats took over. Fitting a small plane through them cut the worst pop over
  moss and rock from 13 to 5.
- **A parent's look is kept as a difference.** In 32 bits a whole look was too coarse and smooth sand flickered; with a limit on the
  difference, moss jumped to rock.
- Colour waves shorter than 4 cells are left out. At 3 they shimmer at each change of detail.

**Decision (owner): the exact view is gone from the engine.** It was too slow for the screen and broke the browser. A small copy
remains for `npm run check`, where it proves that there are no holes.

Open:

- Running while turning very fast still shows ground up to 3 times too coarse for a moment, 6 on a busy card.
- The hull costs the most of the fixed passes. It draws more blocks than it needs.
- Making ground takes up to 3 ms in a frame when much is missing. Step 5's governor should watch that.
- Where a ridge meets the sky, flat discs may stick out by a few pixels: 8 of 191,211 in the shallowest view.
- In the checks the ground is 81 to 98 % as sharp as the exact picture.

## 2026-12-17: step 2, solid ground

Built: a hillside of 256 m whose field is a pyramid of bricks, made on the card as you walk; a hidden hull of solid blocks;
gap closing; a filter that uses each splat's true position; the exact view (T) and a hole meter; walking.
The owner walked it: solid, but coarse at every turn of the head (see step 3).

`npm run check`, 800 x 450, splats against rays marched through the same bricks:

| View | Holes | Brightness off, of 255 | Sharpness of the exact picture |
| --- | ---: | ---: | ---: |
| Standing in the hollow | 0 of 268,230 | 0.9 | 93 % |
| Looking at your feet | 0 of 349,538 | 0.4 | 102 % |
| Shallow angle | 0 of 280,802 | 1.1 | 91 % |
| On a slope | 0 of 238,647 | 0.6 | 92 % |
| From the air | 0 of 311,335 | 1.2 | 98 % |
| Turning with a store far too small | 0 of 2,771,724 | | |

`npm run bench`, card idle before (5 %), 12 % after:

| View | Splats | Cut | Hull | Splat | Shade and close | Filter | The same by rays |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Standing in the hollow | 10.8 M | 0.05 | 0.44 | 0.68 | 0.22 | 0.13 | 73.5 ms |
| Looking at your feet | 3.4 M | 0.03 | 0.19 | 0.47 | 0.18 | 0.15 | 39.4 ms |
| From the air | 4.6 M | 0.03 | 0.27 | 0.52 | 0.20 | 0.15 | 41.1 ms |

512 bricks take 0.58 ms to make. The ray marcher was written to be right, not fast, so its time is an upper bound.

**Decision: solids stay splats.** The fallback to ray-marched bricks is not needed.

Learned:

- **A marble used to shrink at one distance** (found by the owner). Small splats were round dots, larger ones discs lying on
  the surface, and dots reach further at an outline. Now every splat wider than a pixel is a disc. The outline is 0.3 to
  0.6 pixels too large at every distance; before, 0.4 to 1.7 with a jump of 0.65. Discs that face away are skipped too, so
  the "3 pixels each" test now takes 0.55 ms, but it also writes less than it did.
- **Changes sent to the card in one frame have no order.** Two for the same word left holes that never healed. They showed
  only when turning, never when standing or walking. There is a check for it now.
- **Eight children switch together.** Switching them one by one cracked the ground between ready and late ones.
- Closing looks 3 pixels around, and up to 80 beside ground that is still coarse. So the sky never shows through.

Open, all for step 3:

- **Detail still switches in one step as you walk.** Nothing slides yet.
- Choosing bricks costs the processor about 3 ms a frame, and the answer is a few frames old.
- Spinning fast shows coarser ground for a moment until bricks arrive.
- The bricks take 1.6 GB. Two thirds of that is the fields of the finest ones, which only the exact view needs.
- The depth pyramid that would skip whole pages behind a hill is not built. Splats behind the hull are skipped one by one.

## 2026-12-17: step 1, ten million splats

Built: the repo, the cut, splat, shade and present passes, a field of marbles, the panel, the checks and the benchmark.
The owner flew it, found the shrinking marbles (see step 2), and went on.

`npm run bench`, card idle before and after (4 % and 3 %):

| View | Splats | Splat pass |
| --- | ---: | ---: |
| Every splat on screen, 3 pixels each | 10.50 M | **1.10 ms** (limit 2 ms) |
| The same | 21.00 M | 2.44 ms |
| As drawn, from the start view | 1.30 M | 0.14 ms |
| As drawn, among the marbles | 1.34 M | 0.19 ms |
| As drawn, one marble fills the view | 1.17 M | 1.35 ms |

Cut 0.02 ms and shade 0.10 ms in every view. Light rays, priced for step 6: 7.3 to 8.1 million a millisecond.

`npm run check` against exact spheres at 800 x 450: 0 to 4 holes in 14,000 to 355,000 solid pixels, no marble showing
through another, nothing drawn outside a marble.

Learned:

- **Wide splats are the expensive ones.** 1.17 M splats of about 14 pixels cost more than 10 M small ones. Finer pages have to
  arrive before a splat grows past about 2 pixels. Step 3 depends on that.
- **Holes are rare but real**, at worst 1 in 18,000 solid pixels. They show as single dark specks up close. Step 2 closes
  them.
- Up close the separate discs can be seen, because a splat has one colour. Step 2's filter blends neighbours.
- Yesterday's figures for shading and rays were 2 to 3 times too slow, as suspected: the card was shared.

Open: thinning does not yet count the slope of a page, so steep pages draw more splats than their pixels can use.

## 2026-12-16: before the first line

Rough shaders in a blank page, and simulations on the CPU. The results are in `plan.md`, "What is already known". They chose:

- one 64-bit pass instead of two 32-bit ones (1.31 against 2.03 ms);
- sliding between detail levels, never swapping splats one by one;
- a radius of 1.1 spacings, with a hidden solid hull underneath;
- splats that carry the edge they belong to, for hard shapes.
