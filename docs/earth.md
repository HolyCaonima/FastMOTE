# Earth initial conditions

[GMT Earth Relief](https://www.generic-mapping-tools.org/remote-datasets/earth-relief.html)
supplies SRTM15+ v2.7 at 6 arc minutes, pixel registered and Gaussian filtered at
31.5 km full width. [NOAA PSL](https://psl.noaa.gov/data/gridded/data.ncep.reanalysis.html)
supplies NCEP/NCAR Reanalysis 1 monthly long-term means for 1991 to 2020.
The [attribution](../public/earth-data.txt) travels with the packed grids in the executable.

| Field | Published grid | Packed channels |
| --- | --- | --- |
| Signed elevation | 3600 × 1800, pixel centres | R in metres, with two extra polar rows |
| Air temperature and relative humidity at sigma 0.995 | 144 × 73, 2.5° | RG in °C and percent |
| Column precipitable water | 144 × 73 | B in kg/m², clipped at zero after averaging |
| Total cloud cover | 192 × 94 Gaussian | A in percent, interpolated onto the temperature grid |
| East and north winds at sigma 0.995 | 144 × 73 | XYZ in m/s in the second half of the climate texture |

## Coordinates and storage

The sphere keeps MOTE's radius of 6371 km. North is +Y. The Greenwich
meridian points along (15, 0, 8) / 17 to keep the landing site at 104.03624° E.
For east longitude λ and latitude φ, let θ = atan2(8, 15) − λ. The outward
direction is `(cos θ cos φ, sin φ, sin θ cos φ)`. East crossed with north
points out of the planet. Treat latitude as spherical.
The relief starts at 179.95° W, climate at Greenwich. Both textures run south
to north. Only longitude wraps. One cap at each pole removes longitude dependence.
Wind is converted to a world vector before filtering and projected onto the tangent
at the consumer. The annual means weight calendar days across all 30 years.

[The packer](../scripts/prepare-earth.py) writes little-endian binary16, first
3600 × 1802 R16F, then 144 × 146 RGBA16F, 13,142,592 bytes in total.
The SHA-256 digest of the packed seed is
`79b190c2f0599bfe849f74da05289f5e7eb09606cdcba21de914ab531a158e83`.
The [loader](../src/gpu/earth.ts) shares one upload per device. The native app
reads resource 106. The optional page fetches the identical static file.

## From measurements to optics

At level 6, the terrain subtracts the non-negative seed height from the
distance field on a 4096 m lattice. During spline refinement each child
corrects the inherited field towards [surveys read from disk](terrain.md)
through level 11 on the global grid and level 14 near the landing. The
polar caps blend back to the embedded seed. Geological fine detail,
albedo and loose stones are procedural. The seed retains bathymetry for
tinting the sea surface. The land sign test also floods inland depressions
below sea level. There is no water dynamics or tidal model.

[Weather initialisation](../src/shaders/weather-world.wgsl) resamples the grids
onto the six persistent 384 × 384 faces. The optical tree reads that state through
its existing virtual texture. The global cloud datum is the filtered positive
relief. Settling clouds and fog follow the local streaming field. The two surface
estimates can differ, particularly on mountain flanks.

Normalise temperature by clamping `(°C + 35) / 70` to the unit interval. Let
`r` and `c` be relative humidity and total cloud cover as fractions, and `p`
precipitable water divided by 55 kg/m² and clamped to the unit interval.
The initial dimensionless total is `w = 0.05 + 0.33r + 0.12p + 0.32c`.
The liquid share is `0.4c`. Vapour gets the remainder. These are model
coefficients for a plausible initial state. Cloud fraction alone cannot tell
us the vertical distribution of condensed water. Sunlight, uplift, the
normal winds and synthetic weather then evolve this state. The result
represents a simulated year-round climate, with no live observations or seasons.

## Optical support

The highest source sample is 6276 m. The planetary envelope now allows 6400 m
for the datum. Local relief retains its own measured bounds. A vertical ray
can cross this much altitude while staying in one climate column. For a chord
of length L and impact parameter b, the transverse speed on the sphere is at
most b / R, so the shell fit now hands back to full sampling over 7 to 9 km of
projected travel Lb/R. The sag allowance still uses the full chord length.
The linear fit does not bound every change of slope in the relief.
The independent orbital check uses 1152 samples per ray to maintain a short
vertical step across the expanded shell. Earlier comparisons in
[the optical experiments](optical-extent.md) describe the preceding procedural world.

## Reproduction and inspection

The packed file is ready for an offline build. To reproduce it with Python,
install NumPy and h5py, then run `python scripts/prepare-earth.py --check`.
It downloads missing originals to `scratch/earth`, verifies all seven SHA-256
digests and compares the rebuilt payload byte for byte. Omit `--check` to
write the seed. A new upstream version requires an explicit source review.
Rebuild the EXE with `npm run build:native`.

Run `npm run check:planet -- --all` to compare eight registered sites with
published values and check the climate after its cube and virtual page filters.
In the application press **O**, then **F6**. Check the north-up map for the
outline of Africa, the high Tibetan Plateau and the humid Amazon. The sea
turns cyan as water increases. Dry land is ochre, humid land green and high
ground pale. The white
cross marks the point beneath the camera. Close **F6**, toggle
weather off and back on with **Y** to inspect the coast, then press **3** to
descend. Watch for a sudden change in cloud position, a disappearing ridge or
a camera below ground. At **F5**, press **2** to check the base of the plume.
