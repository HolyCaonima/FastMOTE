<p align="center"><img src="assets/logo/mote-gs-banner.png" alt="mote.gs" width="600"></p>

# FastMOTE · Planetary clouds, fog and smoke

The [continuous optical field proposal](docs/optical-field.md) covers the transport model,
[GPU design](docs/optical-runtime.md) and [reproducible CPU tests](docs/optical-experiments.md).
The [Vulkan implementation](docs/optical-live.md) integrates shared cloud, fog and smoke
coefficients along view and light rays. It keeps procedural detail outside the resolved regions.
The [full optical path](docs/optical-range.md) extends the [local integral](docs/optical-extent.md)
through the global climate pages. Distant views and shadows share the same spherical
intervals, including the far side of a grazing cloud bank. At orbital distances the
[terrain depth correction](docs/optical-range.md#轨道地形与光程终点) keeps coarse
splats from cutting rings through the clouds.
[Finite optical queries and measurements](docs/optical-transport.md) cover the GPU
batch API, local light transport, measured errors and the remaining separate camera paths.

**Windows x64** · Run `FastMOTE.exe` from the project root. The app opens a Win32 window and draws
directly into a Vulkan 1.3 swapchain. It needs a graphics driver with 64-bit buffer atomics, dynamic
rendering, large storage buffers and enough device memory for the planet. The executable embeds its
scripts, shader binaries, [Earth seed](docs/earth.md) and licence notices.
**Keep the [terrain directory](public/terrain) with the viewer.** It contains
1.97 GB of offline elevation pages. For a portable installation, copy this
directory beside the executable as `terrain`.

[Solid terrain](docs/terrain.md) starts with GMT's 6 arc minute SRTM15+
relief. A background thread reads 1 minute and 15 second pages from disk
as the camera moves and turns. Copernicus GLO-30 provides 1 arc second
samples over 157 by 195 km around the standard landing. The title bar
shows DEM progress during a refill and DEM fallback for unavailable data.
NOAA PSL's 1991 to 2020 NCEP/NCAR climate normals initialise the global
weather. Run `node scripts/check-terrain.mjs` with Node 24 to check the files.

| Action | Input |
| --- | --- |
| Orbit to ground in 24 seconds, interrupt flight | 3 |
| Orbit, high-altitude join, cloud tops, in cloud, low altitude, ground | O, F1, F2, F3, F4, F5 |
| Cycle 36,000, 384,400 and 1,000,000 km with the planet framed, return to normal orbit | F7, O |
| Toggle the climate and weather pages from orbit or the medium sections near the ground | F6 |
| Move, ascend, descend, look and adjust speed | WASD, Space, C, left drag, wheel |
| Place thin smoke near the landing point | 2 |
| Toggle three overlapping moving smoke puffs at the emitter | 4 |
| Cycle weather, lower or lift clouds, freeze simulation | 1, Z, E |
| Toggle weather or temporal reconstruction | Y, Q |
| Reset, full screen, leave full screen or quit | R, F11, Esc |

The **天气** and **参数** menus select presets and adjust cloud and fog properties, smoke, wind,
scattering, shafts and time of day. Balanced is the default. Run `FastMOTE.exe --fast` or
`FastMOTE.exe --ultra` to change quality.

At **F2**, pick **天气 → 积云**, then **E** to freeze the view. Under **参数 → 云边细节**,
choose **减少** four times to remove fine erosion. The large lobes, gaps and shaded
bases should remain. **增加** restores the edges in steps of 0.25. **R** resets the
scene and detail to 1. The same planet control is `window.mote.fog.cloudDetail`
(0 to 1). Cloud cover, convection, base and depth shape the larger banks.

Press **O** and **F6** for the virtual texture views. The north-up upper panel shows
relief and total water in the pinned climate tiles. The cross marks the camera. The lower one spans 262 km around the point beneath the eye.
Its grid follows the resident octree pages from cyan at 4 km to orange at 33 km. Press **3**
to descend. The panels switch to local sections when the local medium becomes active.
Close the overlay with **F6**.

At **F5**, press **2**, let the smoke rise, then press **E** and **F6**. The two vertical
sections cut through the eye in the direction of travel when moving forwards. The upper
section spans 12 km and the lower one 12 m. The white cross marks the eye. Blue shows cloud,
green shows fog and orange shows smoke. The grid follows actual world cells. The 12 m section samples the compiled optical fields. **F6** closes
the sections and restores temporal upscaling. The **参数** menu adjusts the smoke phase
parameter `g` from −0.9 to 0.9, with 0.35 as an artistic starting point. The browser test
scene exposes `window.mote.fog.smokeG` and `window.mote.fog.section` on the planet.
Use `window.mote.fog.showPuffs` to toggle the example. With that off, set
`window.mote.fog.puffs` to an array of up to four objects such as
`{ centre: [0, 0.6, 0], radius: 0.2, rate: 1.5 }`. The centre is east, up and
north in metres from the emitter. The radius is in metres and the peak
extinction is in inverse metres before the plume strength multiplier.
Each sphere must fit inside the six metre simulation box.

## Build the desktop app

Use Visual Studio 2022 with Desktop development with C++, a Windows SDK, Vulkan SDK 1.3.290 or
newer with `spirv-val` on PATH, CMake 3.24+, rustup and Node 24+. From this folder run

```powershell
npm run build:native
.\FastMOTE.exe
```

The first build downloads a pinned QuickJS-NG archive and a workspace-local Rust toolchain.
Naga compiles the WGSL sources to SPIR-V offline. CMake links the C++ Vulkan renderer and
QuickJS-NG into the executable. Node and the build tools are unnecessary on the target machine.
See [weather design and checks](docs/weather.md) for details.

- `npm run check:transport` compares an independent CPU path tracer with angular sweeps.
- `npm run check:planet` runs numeric probes and an automated window test under Vulkan validation.
- `npm run check:planet -- --all` runs the probes in all three profiles and the window test in Balanced.
- `npm run bench:planet -- balanced` measures a 1080p descent with idle checks and GPU timestamps.
- `npm run bench:planet -- balanced --smoke` measures a ground view with a running emitter. Add `--passes` to separate simulation, field construction and integration.
- `npm run bench:planet -- ultra --passes` also prints weather pass costs per frame and per call.
- `npm run build:native -- -March` builds a matched midpoint control in `scratch/FastMOTE-march.exe`. It changes integration inside smoke cells only. Set `FASTMOTE_EXE` to choose a binary for the native test and benchmark scripts.
- `node scripts/bench-transport.mjs prior.exe FastMOTE.exe scratch/FastMOTE-march.exe` runs five guarded comparisons and a separate pass breakdown. Keep a prior executable before rebuilding.
  Use the [same terrain in every build](docs/optical-timings.md). To continue an interrupted series, append `--resume` and the directory the script printed. The three build hashes must match.
- `node scripts/compare-transport.mjs first second` compares two saved sets of native swapchain BMPs. Preserve `scratch/vk-*.bmp` in a separate directory after each native check. Use `--prior` only for the original 14-frame route.
- `npm run film:planet` sends the Ultra flight to FFmpeg and writes `scratch/showcase/planet-flight.mp4`.

## Optional legacy browser regression scenes

Use `npm run dev` to start the original browser test harness.

With the dev server running, open the [mountain valley](http://localhost:5200/?scene=fog)
and press **Z**. Watch the cloud above the river settle through the ridge, merge with the mist and cast shadows
into it. Press **Z** again to lift it. Try the [cloud-to-river descent](http://localhost:5200/?scene=fog&preset=passage&tour=descent&quality=ultra&hud=0),
[weather cycle](http://localhost:5200/?scene=fog&cycle=1), [windblown smoke](http://localhost:5200/?scene=fog&preset=plume)
and [cloud sea](http://localhost:5200/?scene=fog&preset=inverted&view=above). Choose the preset and grid quality at the top
of the panel. Distances are in metres above the local datum, wind in metres per second.

| Keys | Both scenes |
| --- | --- |
| Y / Z / E | Toggle weather, lower or lift clouds, freeze weather motion |
| L in the valley, 1 on the planet | Run or stop the 72-second weather cycle |
| X / Q / T | Toggle shadows, weather history, time of day |
| H / V | Toggle panel, frame rate |
| WASD / Space / C | Move, rise, descend |

In the valley **R / F / B / O** jump to the ridge, river fog, cloud base and cloud tops. **P** flies through them.
**G** descends from the cloud tops to the river over 22 seconds. **U** shows transmittance, with white for clear
and black for opaque. The valley uses a fixed triangle mesh, procedural trees and screen-space reflections.
The [MOTE planet](http://localhost:5200/) uses the same weather over splats and requires `atomic-vec2u-min-max`.
Its **F / O / U** keys keep their original walk, orbit and upscaling functions.

See [weather design and validation](docs/weather.md) for the near raster grid, far integration, lighting,
performance and limits. Run `npm run check:fog`, `npm run quality:weather` and `npm run bench:weather -- balanced 1920`.
With FFmpeg installed, `npm run film:weather` captures a 36-second valley film in `scratch/showcase/`.
The design notes include an optional offscreen capture for the planet.

# mote.gs

mote.gs is a WebGPU engine that draws whole worlds as Gaussian splats made straight from a density field, with no training,
from orbit down to a pebble. It is written in TypeScript and hand-written WGSL, with no engine framework, no triangles for
the ground and no sorting.

**Live demo: [mote.gs](https://mote.gs)** · [Video on X](https://x.com/3merillon/status/2134029486584901721) · [Source on GitHub](https://github.com/3merillon/mote) · By [@3merillon](https://x.com/3merillon)

> Needs desktop Chrome or Edge 157 or newer and a GPU that meets the [WebGPU requirements](#requirements).
> Firefox, Safari and phones cannot run it yet.

<p align="center"><img src="assets/media/orbit-to-pebble.webp" width="960" alt="One flight from far out in space, past the curve of the planet and through the air, down to boulders and stones on a meadow at sunset"></p>
<p align="center"><em>From orbit down to the stones in six seconds, in one flight. The whole film is <a href="https://x.com/3merillon/status/2134029486584901721">on X</a>.</em></p>

<table>
  <tr>
    <td><img src="assets/media/overhang.jpg" alt="A rock that leans out over a valley, lit low by the sun, with loose stones at its foot"></td>
    <td><img src="assets/media/snowy-peak.jpg" alt="A snowy summit in evening light above bare brown hills"></td>
    <td><img src="assets/media/dusk.jpg" alt="Dusk over a mountain range: a purple sky over an orange horizon, a snowy peak in shadow below"></td>
  </tr>
  <tr>
    <td><img src="assets/media/from-space.jpg" alt="The curve of the planet from high above, under a thin blue band of air"></td>
    <td><img src="assets/media/planet.jpg" alt="The planet from orbit: brown land with snow on its heights, half in light"></td>
    <td><img src="assets/media/boulders.jpg" alt="Boulders and stones of every size on a green meadow at sunset"></td>
  </tr>
</table>

## What is new

Splat renderers usually draw a scene that was captured and trained beforehand. mote has nothing to capture: every splat is
made on the graphics card, from the field that defines the world, at the moment it is needed.

- **Made, not trained.** A splat's place, the way it faces, its colour and its roughness are worked out once, when its brick
  is made, never per pixel per frame. What is too small to show is averaged into the colour rather than left out.
- **One world, from orbit to a pebble.** A planet the size of the Earth (6,371 km round) in 29 levels, from 60,000 km away
  down to grit 1.4 mm across. Each brick of 16 x 16 x 16 cells is made from its parent's field plus new detail, so a
  mountain range far away and a pebble at your feet cost the same. Boulders, stones and gravel all come from one rule.
- **No pops, no cracks.** Every splat knows its parent's look and slides from it to its own. The eight children of a brick
  open together, and only once their parent has finished sliding, so fine and coarse ground meet on the same surface.
- **The card decides.** Which bricks exist, which are made next, which are drawn and which are let go is all worked out in
  compute shaders. The processor only starts about 60 passes a frame.
- **Nearest wins, no sort.** Each splat writes its nearness and its number in one 64-bit atomic. A hidden hull of solid
  cells hides what is behind it and catches the gaps; a filter blends neighbouring splats at their true positions.
- **Light every frame.** Sun shadows, sky light and light thrown back by the ground come for each pixel from nested charts
  of the ground, drawn a few at a time. The air gives the sky, the colour of the sun and the haze through a day of 24 minutes.
- **Smoothing over time and an upscaler**, after FidelityFX Super Resolution 2: anti-aliasing with every pixel drawn, or
  1440 lines shown at 4K.
- **Whole-number places.** A place is a whole number of steps of 1/256 m plus a small rest, so a world as large as the
  Earth holds still to 0.0003 of a pixel.
- **Checked against the truth.** `npm run check` compiles every shader in real Chrome on the real card and compares the
  picture, pixel by pixel, with exact spheres and with rays marched through the same ground.

On an RTX 3080 (10 GB) in Chrome 159 a frame standing at the start takes about 10 ms at 2560 x 1440. At 4K it takes 19 to 24 ms with
every pixel drawn, or 11 to 14 ms with 1440 lines drawn and the upscaler making up the rest (key I).

The plan behind it is in [docs/plan.md](docs/plan.md), and every measurement and decision, dated, in [docs/log.md](docs/log.md).
Not built yet: crisp solids such as houses, trees, water, digging, and characters.

## Requirements

- **Browser:** Chrome or Edge 157 or newer, on a desktop computer. No slower path is built for others.
- **WebGPU features:** `atomic-vec2u-min-max` (64-bit atomics), `subgroups`, `texture-formats-tier1` and
  `float32-filterable`. `timestamp-query` is used when it is there, to time the passes on the panel.
- **No `shader-f16` needed.** The ground's fields are 16-bit floats kept two to a 32-bit word, so every card gets the
  same world and the same store. Gerry ([@gerrywastaken](https://github.com/gerrywastaken)) made half precision optional
  in [#1](https://github.com/3merillon/mote/pull/1) and ran mote on a GTX 1080 Ti.
- **WebGPU limits:** 25 KB of workgroup memory (`maxComputeWorkgroupStorageSize`), above the default of 16 KB. No shader
  binds more than the default 8 storage buffers. To see what your browser offers, paste
  `(await navigator.gpu.requestAdapter()).limits` into its console.
- **GPU memory:** about 5 GB at 1920 x 1080, of which the ground store takes 3.8; `?room=1` halves the store.
- **To build it:** Node 24.

## Run it

```powershell
npm install
npm run dev
```

Then open http://localhost:5200 for a world as large as the Earth, or http://localhost:5200/?scene=marbles for 10.5 million
splats of marbles. `npm run build` puts a static site in `dist/`, ready for any host.

## Controls

| Key | Does |
| --- | --- |
| Click, then mouse | Look around. Esc lets the mouse go. Dragging works too |
| W A S D or arrows | Move. When flying, Space goes up and C down |
| C while walking | Kneel, to look at a pebble |
| F | Walk or fly. You start flying, 1.7 m above the ground |
| Shift | Five times faster |
| Wheel | Sets the speed. Up to a few hundred metres that is how fast you fly; higher up you go faster by yourself. Near the ground 600 m/s is the most, and a fall is braked |
| L held, mouse | Drags the sun through the day. The slider on the panel does the same |
| T | Lets the day run: 24 hours in 24 minutes |
| O | Go to orbit. R brings you back to the ground |
| R | Back to the start |
| X | Shadows, on or off |
| N | Slide detail in, or switch it at once |
| K | Pop meter: how much the picture jumps when detail changes, in patches of 4 x 4 pixels and in single ones. Draws everything twice |
| M | Magenta sky, so that a hole in the ground cannot hide |
| G | Close gaps, on or off |
| J | Blend neighbouring splats, on or off |
| B | Draw every splat, needed or not |
| P | Colour by page |
| U | Smoothing over time, on or off: anti-aliasing, and the upscaler when fewer lines are drawn than shown. Off, a plain stretch |
| I | Draw two thirds of the window's lines (1440 of a 4K screen's 2160) and let the upscaler make up the rest, or every pixel again |
| H | Hides the panel, or shows it again; so does the round button with the mark. Nothing is timed while it is hidden |
| V | Frame rate in the bottom right corner, on or off |

The switches have buttons on the panel too.

By default mote draws every pixel of the window. Use `?height=1440` to draw fewer lines on a taller screen and upscale.
`?room=2.5` gives the ground 2.5 times 1.9 GB (2 unless asked, at most about 2.6 on a card whose buffers stop at 2 GB).
Use `?scene=marbles&splats=20` to make 20 million splats of marbles.

## Levers

In the browser's console. Without an argument each one tells you its value.

| Lever | Means | Starts at |
| --- | --- | --- |
| `mote.radius(1.1)` | Size of a splat, in distances between splats | 1.1 |
| `mote.spacing(1)` | Pages are thinned until splats are this many pixels apart | 1 |
| `mote.detail(1.5)` | Ground cells may look this many pixels wide before they are split | 1.5 |
| `mote.build(384)` | Families of eight bricks made in one frame, at most | 384 |
| `mote.blend(0.35)` | Least reach of the filter that blends splats, in pixels | 0.35 |
| `mote.widest(96)` | Splats with a larger radius, in pixels, are drawn by the triangle hardware instead of a loop | 96 |
| `mote.govern(false)` | Lets the governor rest, which otherwise paces the making of ground to the time a frame has left | true |
| `mote.making(6)` | Milliseconds a frame spent making ground, at least, while ground on screen is too coarse. Less: smoother frames while moving, ground that comes later | 6 |
| `mote.room(2)` | Size of the ground store, times 1.9 GB, at most what the card's buffers hold. The page starts again with it | 2 |
| `mote.height(1440)` | Lines drawn inside; the upscaler makes up the rest of the window's. 0 draws every pixel of the window | the window's |
| `mote.upscale(true)` | Smoothing over time and the upscaler. Off: one frame, stretched | true |
| `mote.sharpen(0.5)` | How far the shown picture is sharpened, 0 to 1. 0 is off | 0.5 |
| `mote.history(16)` | Frames the history holds at most. More: smoother at rest, slower to let go | 16 |
| `mote.ages(true)` | Red where the history is young (just uncovered, or let go), green where it is full | false |
| `mote.shownDetail(1)` | While upscaling, how far ground and splats are made for the pixels shown rather than those drawn, 0 to 1. 0 is cheaper and as soft as a stretch | 1 |
| `mote.time(15.5)` | Time of day where the walk begins, in hours | 15.5 |
| `mote.sun(-0.52, 0.66, -0.54)` | Direction of the sun, for a sun the clock does not put anywhere | |
| `mote.haze(1)` | Dust in the air, times what is usual. 0 is the clearest air there is | 1 |
| `mote.bounce(1)` | Light thrown back by the ground, times what is true | 1 |
| `mote.exposure(1)` | Brightness, on top of what the eye gets used to | 1 |
| `mote.skyline(false)` | Lets every place see the whole sky, to see what the skyline does | true |
| `mote.splats(20)` | Marbles only: builds the scene again with this many million splats | 10.5 |

## Check it

- `npm run check` type-checks, compiles every shader in real Chrome on the real card, and compares the picture with exact
  spheres and with rays marched through the same ground, pixel by pixel. It also turns round, falls, flies low at
  full speed, runs out of room, and starts the page itself, which must say nothing in the console. `npm run check -- flight`
  runs only the checks with that word in their name. A check that fails on a picture saves it in `scratch/`: the splats,
  the exact picture, and where they differ. The full run takes about 8 minutes. One check, fast flight into rock, takes five
  minutes on its own and runs only when named: `npm run check -- "fast flight"`.
- `npm run bench` times the passes. It refuses when the card is busy with something else.
- `node scripts/shot.ts scratch/out.png "?scene=marbles" "window.mote.camera.look([0,2,-9],[0,2,0])"` takes a picture.

## How it fits together

[AGENTS.md](AGENTS.md) is the map of the code and its rules: the order of the passes, how a brick is made, how light and
the upscaler work, and the mistakes that were made once and must not be made again.

## Licence

MIT: see [LICENSE](LICENSE). The upscaler (`src/gpu/upscaler.ts`, `src/shaders/upscale.wgsl`, `src/shaders/sharpen.wgsl`)
is derived from [@pmndrs/upscaler](https://github.com/pmndrs/upscaler) and AMD FidelityFX Super Resolution, both MIT; their
notices are in [src/gpu/LICENSE-pmndrs-upscaler.txt](src/gpu/LICENSE-pmndrs-upscaler.txt).

Ideas borrowed, with thanks: thinning pages of splats to the density of pixels (Dreams, Media Molecule, 2015), sliding
between a parent and its children (Hierarchical 3D Gaussians, 2024), and nearest-wins 64-bit writes (Nanite).
