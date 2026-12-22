"""Pack measured land separately from the climate grid. Python, numpy, imagecodecs and tifffile."""
import argparse
import hashlib
import math
from pathlib import Path
import urllib.request
import struct
import zlib
import os
import tempfile
from concurrent.futures import ThreadPoolExecutor

import imagecodecs
import numpy as np
import tifffile

ROOT = Path(__file__).resolve().parents[1]
CACHE = Path(os.getenv('FASTMOTE_SOURCES', ROOT / 'scratch/terrain'))
PUBLIC = ROOT / 'public/terrain'
GMT = 'https://oceania.generic-mapping-tools.org/server/earth/earth_relief/earth_relief_{}/'
COP = 'https://copernicus-dem-30m.s3.eu-central-1.amazonaws.com/'
EDGE = 7200
PAGE, PAD = 240, 2
COUNT = 70329
GROUP = 512
CENTRE = (104, 36)
SOURCES = {name: digest for digest, name in (line.split() for line in
           Path(__file__).with_name('terrain-sources.sha256').read_text().splitlines())}


def source(name):
    path = CACHE / name
    if not path.exists():
        url = GMT.format(name[-9:-4]) + name if name.endswith('jp2') else COP + name[:-4] + '/' + name
        print('Fetching', name, flush=True)
        with urllib.request.urlopen(url, timeout=90) as response:
            data = response.read()
        if hashlib.sha256(data).hexdigest() != SOURCES[name]:
            raise ValueError('Unexpected download ' + name)
        path.write_bytes(data)
    if hashlib.sha256(path.read_bytes()).hexdigest() != SOURCES[name]:
        raise ValueError('Changed grid ' + name)
    return path


def planet(fine):
    # GMT's pixel registered JPEG 2000 tiles start in the north, in half metres.
    degree, side, code = (10, 2400, '15s') if fine else (30, 1800, '01m')
    n = side // degree
    work = tempfile.TemporaryFile(dir=CACHE)
    a = np.memmap(work, dtype='<i2', mode='w+', shape=(180*n, 360*n))
    def read(job):
        x, y = job
        tag = f'{"N" if y >= 0 else "S"}{abs(y):02d}{"E" if x >= 0 else "W"}{abs(x):03d}'
        raw = imagecodecs.jpeg2k_decode(source(f'{tag}.earth_relief_{code}_p.jp2').read_bytes(), numthreads=1)
        if raw.shape != (side, side) or raw.dtype != np.int16:
            raise ValueError('Unexpected GMT tile ' + tag)
        a[(90-y-degree)*n:(90-y)*n, (180+x)*n:(180+x+degree)*n] = raw
    jobs = [(x, y) for y in range(-90, 90, degree) for x in range(-180, 180, degree)]
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(read, jobs))
    return a


def region():
    # GeoTIFF point registration. East and south edges belong to the next tile.
    a = np.empty((EDGE, EDGE), np.float32)
    half = EDGE // 2
    for i in range(2):
        for j in range(2):
            x, y = CENTRE[0]-1+i, CENTRE[1]-j
            name = f'Copernicus_DSM_COG_10_N{y:02d}_00_E{x:03d}_00_DEM.tif'
            with tifffile.TiffFile(source(name)) as f:
                m = f.geotiff_metadata
                np.testing.assert_allclose(m['ModelTiepoint'][3:5], [x, y+1])
                np.testing.assert_allclose(m['ModelPixelScale'][:2], [1/3600]*2)
                if m['GTRasterTypeGeoKey'] != 2 or f.pages[0].shape != (3600, 3600):
                    raise ValueError('Unexpected Copernicus grid ' + name)
                u, v = (1-i)*(3600-half), (1-j)*(3600-half)
                a[j*half:(j+1)*half, i*half:(i+1)*half] = f.pages[0].asarray(maxworkers=2)[v:v+half, u:u+half]
    if not (0 < a.min() < a.max() < 9000):
        raise ValueError('Missing or invalid regional heights')
    return a


def reference():
    # The entire 4 km square lies on a single source tile. Bypass the
    # atlas, registration code, half floats and all regional filtering.
    raw = tifffile.imread(source('Copernicus_DSM_COG_10_N36_00_E104_00_DEM.tif'), maxworkers=1)
    lon = math.atan2(8, 15) + math.atan2(4, 1)
    lat = math.atan2(3, math.sqrt(17))
    delta = np.arange(-2000, 2001, 50) / 6371000
    x = (np.degrees(lon + delta / math.cos(lat)) - 104) * 3600
    y = (37 - np.degrees(lat + delta)) * 3600
    x, y = np.meshgrid(x, y)
    i, j = x.astype(int), y.astype(int)
    upper = (1-x+i)*raw[j, i] + (x-i)*raw[j, i+1]
    lower = (1-x+i)*raw[j+1, i] + (x-i)*raw[j+1, i+1]
    heights = (1-y+j)*upper + (y-j)*lower
    return ''.join(','.join(f'{h:.2f}' for h in row) + '\n' for row in heights)


def encode(a):
    # Preserve all 16 bits. A short delta is a signed byte, 0x80 escapes
    # to one absolute little-endian word. The predictor restarts per page.
    a = a.astype('<u2').ravel()
    delta = np.diff(a, prepend=np.uint16(0)).view('<i2')
    escape = (delta < -127) | (delta > 127)
    delta[escape] = -128
    head = delta.astype('i1').tobytes()
    return head + a[escape].tobytes()


def world(grid, base):
    rows, cols = grid.shape
    top = round(grid[0].mean())
    bottom = round(grid[-1].mean())
    # One strip of pages, including the two samples on either side.
    w = cols // PAGE
    for y in range(rows // PAGE):
        iy = np.arange(y*PAGE-PAD, (y+1)*PAGE+PAD)
        strip = np.pad(grid[iy.clip(0, rows-1)], ((0, 0), (PAD, PAD)), mode='wrap')
        strip[iy < 0] = top
        strip[iy >= rows] = bottom
        for x in range(w):
            h = strip[:, x*PAGE:(x+1)*PAGE+2*PAD]
            tile = base + y*w + x
            if h.max() <= 0:
                yield tile, b''
            else:
                # GMT's 15s originals and 1m averages have half metre steps.
                yield tile, encode(h.astype('i4') + 32768)


def local():
    grid = region()
    tile = 69120
    for level in range(5):
        n = (len(grid)+PAGE-1)//PAGE
        # Constant continuation outside the crop. The blend ends inside it.
        padded = np.pad(grid, (PAD, PAD+n*PAGE-len(grid)), mode='edge')
        for y in range(n):
            for x in range(n):
                h = padded[y*PAGE:(y+1)*PAGE+2*PAD, x*PAGE:(x+1)*PAGE+2*PAD]
                q = np.rint((h-1024)*16)
                if q.min() < 0 or q.max() > 65535:
                    raise ValueError('Regional height out of range')
                yield tile, encode(q)
                tile += 1
        if level < 4:
            k = len(grid)//2
            grid = grid.reshape(k, 2, k, 2).mean(axis=(1, 3))
    assert tile == COUNT


def save(path, payload, check):
    if check:
        if path.read_bytes() != payload:
            raise ValueError('Terrain mismatch ' + path.name)
    else:
        path.write_bytes(payload)


def pack(pages, index, check):
    shard, data = -1, bytearray()
    def flush():
        if data:
            save(PUBLIC / f'dem-{shard}.bin', data, check)
    for tile, payload in pages:
        if tile // GROUP != shard:
            flush()
            shard, data = tile // GROUP, bytearray()
        if payload:
            index[tile] = (len(data), len(payload), zlib.adler32(payload))
            data.extend(payload)
    flush()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    CACHE.mkdir(parents=True, exist_ok=True)
    PUBLIC.mkdir(parents=True, exist_ok=True)
    save(ROOT / 'native/terrain-reference.csv', reference().encode('ascii'), args.check)
    index = np.zeros((COUNT, 3), '<u4')
    pack(local(), index, args.check)
    for fine, first in [(False, 0), (True, 4096)]:
        print('Packing', '15s' if fine else '1m', flush=True)
        grid = planet(fine)
        pack(world(grid, first), index, args.check)
        del grid
    header = struct.pack('<4sIII', b'FVT2', COUNT, PAGE+2*PAD, GROUP)
    save(PUBLIC / 'index.bin', header + index.tobytes(), args.check)
    print('Land pages', np.count_nonzero(index[:, 1]), 'bytes', index[:, 1].sum())


if __name__ == '__main__':
    main()
