"""Rebuild the offline GPU seed from published global grids. Requires numpy and h5py."""
import argparse
import calendar
import hashlib
from pathlib import Path
import urllib.request

import h5py
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / 'scratch/earth'
OUTPUT = ROOT / 'public/earth-v1.bin'
GMT = 'https://oceania.generic-mapping-tools.org/server/earth/earth_relief/'
PSL = 'https://downloads.psl.noaa.gov/Datasets/ncep.reanalysis.derived/surface/'
COVER = 'tcdc.eatm'
DEM = 'earth_relief_06m_p.grd'
# NOAA PSL, Boulder, Colorado, USA. Keep one baseline and one sigma level.
SOURCES = {
    COVER: '61c7021d96fdf65d06ca63c8b1106b2e0dd94b93412a41b80463f3b306f7ef7e',
    DEM: 'b881500f34739b844658ecb00ce86d9352f9a2a45a1e88f26b914d496ea1b38e',
    'air.sig995': '31e6f601fd8e1ecc0bd63e9907ae9e0f931fe675c397ab608abe191b15576619',
    'rhum.sig995': '833dcce090511cf5e98b4e49dde6a05c76720c5a6e81732b37f991ff5bb71113',
    'uwnd.sig995': '41649c0ba4326a1d4d7963e9e36cda14642599bd34cf592a9126c34372ce6700',
    'vwnd.sig995': '445914f95dfea811cdc9572a7e8a25d197e24da60e739d05dafdf2e9022294a7',
    'pr_wtr.eatm': 'f4d444d3bda8f4c0ff2a841540eed4699a1ec8c83a6fc38a674234777b8ab36b',
}


def source(key):
    name = key if key == DEM else key + '.mon.ltm.1991-2020.nc'
    path = CACHE / name
    if not path.exists():
        folder = PSL.replace('/surface/', '/other_gauss/') if key == COVER else PSL
        url = (GMT if key == DEM else folder) + name
        print('Fetching', url)
        with urllib.request.urlopen(url, timeout=90) as response:
            data = response.read()
        if hashlib.sha256(data).hexdigest() != SOURCES[key]:
            raise ValueError(f'Unexpected download for {name}')
        path.write_bytes(data)
    if hashlib.sha256(path.read_bytes()).hexdigest() != SOURCES[key]:
        raise ValueError(f'Source changed: {path}')
    return h5py.File(path, 'r')


def terrain():
    # The GMT grid is pixel registered, south first, starting west of Greenwich.
    with source(DEM) as f:
        np.testing.assert_allclose(f['lon'][:], np.arange(3600)/10 - 179.95, atol=1e-7)
        np.testing.assert_allclose(f['lat'][:], np.arange(1800)/10 - 89.95, atol=1e-7)
        z = f['z']
        raw = z[:]
        if z.attrs['long_name'] != b'elevation (m)' or np.any(raw == z.attrs['_FillValue']):
            raise ValueError('Invalid relief')
        h = raw.astype(np.float64)*z.attrs['scale_factor']
        np.testing.assert_allclose([h.min(), h.max()], [-10210, 6276])
        # At each pole, interpolate to a longitude-independent cap.
        return np.vstack([np.full(3600, h[0].mean()), h, np.full(3600, h[-1].mean())])


def normals():
    days = [sum(calendar.monthrange(y, m)[1] for y in range(1991, 2021)) for m in range(1, 13)]
    lon = np.arange(144)*2.5
    lat = np.arange(73)*2.5-90
    def mean(key, units):
        with source(key) as f:
            np.testing.assert_allclose(f['lon'][:], lon)
            np.testing.assert_allclose(f['lat'][:], lat[::-1])
            var = f[key.split('.')[0]]
            raw = var[:]
            if (var.attrs['units'] != units or raw.shape != (12, 73, 144)
                    or not np.all(np.isfinite(raw)) or np.max(np.abs(raw)) > 500):
                raise ValueError(f'Invalid variable {key}')
            a = raw.astype(np.float64)*var.attrs.get('scale_factor', 1)+var.attrs.get('add_offset', 0)
            return np.average(a[:, ::-1], axis=0, weights=days)
    t = mean('air.sig995', b'degC')
    rh = mean('rhum.sig995', b'%')
    pw = np.maximum(0, mean('pr_wtr.eatm', b'kg/m^2'))
    u, v = mean('uwnd.sig995', b'm/s'), mean('vwnd.sig995', b'm/s')
    # Align Greenwich with the original camera route. Interpolate world
    # vectors so longitudes on opposite sides of a pole share one wind.
    a = np.arctan2(8, 15) - np.deg2rad(lon)
    b = np.deg2rad(lat[:, None])
    x = u*np.sin(a)-v*np.sin(b)*np.cos(a)
    y = v*np.cos(b)
    z = -u*np.cos(a)-v*np.sin(b)*np.sin(a)
    wind = np.stack([x, y, z, np.zeros_like(t)], axis=-1)
    # Total cloud cover is on a different, Gaussian latitude grid.
    # Its caps take the zonal mean of the closest ring.
    with source(COVER) as f:
        raw = f['tcdc'][:]
        y = f['lat'][:][::-1]
        x = f['lon'][:]
        np.testing.assert_allclose(x, np.arange(192)*1.875)
        if (raw.shape != (12, 94, 192) or f['tcdc'].attrs['units'] != b'%'
                or not np.all(np.diff(y) > 0) or not np.all((raw >= 0) & (raw <= 100))):
            raise ValueError('Invalid total cloud cover')
        gauss = np.average(raw.astype(np.float64)[:, ::-1], axis=0, weights=days)
        rows = np.array([np.interp(lon, x, row, period=360) for row in gauss])
        cover = np.array([np.interp(lat, y, col) for col in rows.T]).T
        cover[0] = gauss[0].mean()
        cover[-1] = gauss[-1].mean()
    state = np.stack([t, rh, pw, cover], axis=-1)
    for block in [state, wind]:
        for row in (0, -1):
            block[row] = block[row].mean(axis=0)
    return np.vstack([state, wind])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    CACHE.mkdir(parents=True, exist_ok=True)
    h, air = terrain(), normals()
    blob = h.astype('<f2').tobytes()+air.astype('<f2').tobytes()
    if args.check:
        if OUTPUT.read_bytes() != blob:
            raise ValueError('Packed Earth seed does not match the published data')
    else:
        OUTPUT.write_bytes(blob)
    print(OUTPUT.name, len(blob), hashlib.sha256(blob).hexdigest())
    print('Elevation in metres', h.min(), h.max(), 'Air T / RH / PW extrema',
          air[:73, :, :3].min(axis=(0, 1)), air[:73, :, :3].max(axis=(0, 1)))
