# Terrain pages from disk

The executable contains the [6 arc minute Earth seed](earth.md), attribution
and shaders. Keep [public/terrain](../public/terrain) with the viewer.
For a stand-alone copy, put that directory beside the executable as
`terrain`. The native loader looks in `terrain` and `public/terrain` beside
the executable and up to four parent directories. Set `FASTMOTE_TERRAIN_DIR`
to the directory containing `index.bin` to select a different installation.
An explicit setting disables the search.

## What is measured

| Dataset | Sample spacing at 36° N | Use |
| --- | --- | --- |
| [GMT SRTM15+ v2.7](https://www.generic-mapping-tools.org/remote-datasets/earth-relief.html), 6 arc minutes | 9.0 by 11.1 km | Embedded globe and climate datum |
| GMT 1 arc minute | 1.50 by 1.85 km | First corrections from disk |
| GMT 15 arc seconds | 375 by 463 m | Original global elevation grid |
| [Copernicus GLO-30](https://registry.opendata.aws/copernicus-dem/), 1 arc second | 25 by 31 m | Regional surface around 104° E, 36° N |

The two GMT layers on disk are pixel registered with half metre vertical
steps. The original 15 second grid has four times as many samples per axis
as the previous 1 minute layer. The four Copernicus tiles now cover their
full 7200 by 7200 point grid from 103° to 105° E and 35° to 37° N. The
central 157 by 195 km receive full weight. The next 354 arc seconds on
each side blend into the global grid. The regional levels retain heights
in 1/16 m steps relative to 1024 m. This limits rounding during storage.
It does not improve the survey's accuracy. GLO-30 includes buildings and
vegetation. We treat both datasets as metres above sea level on MOTE's
sphere without a geoid conversion. See the [credits](../public/terrain-data.txt).

## From camera to physical slots

The [scheduler](../src/gpu/terrain-data.ts) uses the camera, the predicted
position and heading, and the angle towards the ground. A view change
of about 0.15 radians or a displacement over 650 m updates the request
order. The windows shift by up to two pages towards the view. Nearby
tiles have priority even when the viewer looks towards the horizon.
At orbital heights above 5500 km the disk queue is empty. Lower heights
enable the finer windows. Previously loaded pages can stay until reused.

| Level | Page interior | Physical slots | Start loading below |
| --- | --- | ---: | ---: |
| 1 minute | 4° | 100 | 5500 km |
| 15 seconds | 1° | 180 | 1800 km |
| Regional 16, 8, 4, 2, 1 seconds | 64, 32, 16, 8, 4 arc minutes | 4, 16, 64, 100, 100 | 680, 420, 280, 185, 110 km |

These are prefetch ceilings above sea level. The octree still decides
which geometry is needed. Each square page has 240 samples per side and
two neighbours beyond each edge. A 976 by 976 by 36 RG8 texture holds
the cache. The two channels carry a word's low and high bytes. The shader
recombines them after bilinear filtering. The 564 tags and the texels
cost 68,587,728 bytes (65.41 MiB) before driver alignment. The previous
atlas occupied 261.63 MiB. Both numbers exclude the unchanged Earth seed.

The [native worker](../native/terrain.hpp) reads a small index, then seeks
to each compressed page in a shard of at most 512 virtual tiles. Ocean
pages with no positive samples in their footprint need no payload. The
worker validates lengths and Adler-32 checksums before decoding. The
ready queue holds at most 32 pages. Up to 16 pages (1.82 MiB) are copied
per frame. Each upload precedes its new tag, with staging memory held by
the frame fence. A camera cut replaces queued work and discards obsolete
completions. The renderer never waits for the disk thread. The optional
web viewer uses the same directory and requires HTTP range support.

The window title shows DEM progress during a refill. `DEM fallback` means
a required file is missing or invalid. In that case the shader tries a
coarser level, down to the seed. Repair the data and restart the viewer.
A missing survey can put the preset landing below the coarse ground.
The runtime makes no network requests in the native application.

## From pages to geometry

[The split gate](../src/shaders/terrain-ready.wgsl) checks the parent and
child stencils before accepting new work. A missing tag keeps the parent
visible, even if a different tile still occupies that slot. A tag for a
known empty or unreadable tile permits fallback. Existing geometry stays
valid when a physical slot is reused. A returned tile allows refinement
without restarting the whole tree. At the edge of a window detail can
stop at the last completed level. Longitude wraps at the date line.
The meridians converge at the poles, so the fine grids fade back to
the embedded seed from 80° to 84° in both hemispheres.

[Refinement](../src/shaders/refine.wgsl) starts from the stored parent
coefficients. The seed enters at level 6, the 1 minute grid at levels 7
and 8 and the 15 second grid at levels 9 through 11. In the regional
survey a pyramid of area averages takes over from level 10 through level
14. Sample centres shift half an input spacing on each reduction.
Corrections are limited to 1.2 child cells per level. The cubic field
smooths peaks and troughs. Smaller waves remain procedural from level 12
outside the region and level 16 within its core. The measured slope
modulates the crags. Rock beds, loose stones and colour remain procedural.
The sea still uses the sign of the heights. There is no water dynamics,
reconstruction of buildings or detailed seabed geometry.

The planetary weather datum still uses the coarse seed. Local ground
probes, fog and plume contact read the refined field. F6 in orbit shows
the climate pages and cannot validate ground geometry.

## Measured reproduction

The landing grid measures the agreement between the stored field and
the source DSM from a fixed view. Finer rocks and geological detail
become visible at ground level. These errors do not measure the accuracy
of the survey itself.

| 4 by 4 km around the landing | Previous atlas | Paged grid |
| --- | ---: | ---: |
| Mean absolute difference | 0.338 m | 0.284 m |
| 95th percentile | 1.081 m | 1.032 m |
| Largest difference | 7.586 m | 7.428 m |
| Cosine similarity of 12,960 east and north rises | 0.99714 | 0.99747 |
| Total relief, source 262.99 m | 258.06 m | 257.84 m |

At 87° E, 28° N the source samples interpolate to 5453.75 m on the
1 minute layer and 5368.75 m on the 15 second layer. The camera probe
after streaming hit 5354.22 m. The coarse global grid, field smoothing
and smaller procedural waves still limit mountain detail outside the
regional survey.

## Checks

* With Node 24 run `node scripts/check-terrain.mjs`. This exercises the
  scheduler, wraps longitude, verifies all 29,941 payloads, checks 55,930
  adjacent edges and samples both global layers and four reductions.
  `--plan` runs the camera checks alone.
* The optional rebuild needs Python, NumPy, imagecodecs and tifffile.
  `python scripts/prepare-terrain.py --check` fetches missing sources
  into `scratch/terrain`, checks [724 hashes](../scripts/terrain-sources.sha256)
  and compares the packed output byte for byte. Omit `--check` to rebuild.
  Allow about 12 GB free for sources, output and temporary work.
* Run `npm run build:native` then `npm run check:planet -- --all`.
  [The native check](../native/verify-terrain.js) moves the camera to
  87° E, 28° N and back, checks the remote height, page replacements and
  uploads at rest, then traces 6,561 rays through real bricks on a 50 m
  grid over 4 by 4 km. The [reference](../native/terrain-reference.csv)
  comes straight from the source GeoTIFF. It bypasses the atlas and the
  filtering code. The foot ray separately tests the close view.

By hand, press O, Y, 3 to descend in clear air. Follow the same valley
while the DEM counter advances. At F4 rotate 180° and back. The loading
counter should clear and stay off when still. Watch for missing strips,
displaced ridges or an abrupt change underfoot. At F5 check for a fall or
a buried camera. Use Y, 2 to inspect smoke against the ground.
