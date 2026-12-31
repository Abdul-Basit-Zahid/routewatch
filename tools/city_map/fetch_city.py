"""Islamabad's part of two open maps: Overture's buildings, OpenFreeMap's roads, parks and names (zoom 14)."""
import json, math, os, sys, requests, gzip, time
from concurrent.futures import ThreadPoolExecutor
from pmtiles import PM
B = 'https://overturemaps-extras-us-west-2.s3.us-west-2.amazonaws.com/tiles/2026-12-16.0/buildings.pmtiles'
W, S, E, N = (72.8, 33.52, 73.3, 33.82)

def xy(lon, lat, z=14):
    n = 1 << z
    r = math.radians(lat)
    return (int((lon + 180) / 360 * n), int((1 - math.asinh(math.tan(r)) / math.pi) / 2 * n))
x0, y1 = xy(W, S)
x1, y0 = xy(E, N)
x0, y0, x1, y1 = (x0 // 4 * 4, y0 // 4 * 4, x1 // 4 * 4 + 3, y1 // 4 * 4 + 3)
T = [(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)]
os.makedirs('raw', exist_ok=True)


if __name__ == '__main__':
    u = requests.get('https://tiles.openfreemap.org/planet', timeout=30).json()['tiles'][0]
    p = PM(B)
    t0 = time.time()
    places = [(x, y, p.find(14, x, y)) for x, y in T]
    print(len(T), 'tiles; buildings', round(sum((f[1] for *_, f in places if f)) / 1000000.0, 1), 'MB compressed', round(time.time() - t0), 's', flush=True)
    if '--go' in sys.argv:

        def one(t):
            x, y, f = t
            for k in ('b', 'm'):
                fn = f'raw/{k}_{x}_{y}.pbf'
                if os.path.exists(fn):
                    continue
                if k == 'b':
                    d = gzip.decompress(p.get(*f)) if f else b''
                else:
                    r = requests.get(u.format(z=14, x=x, y=y), timeout=40)
                    r.raise_for_status()
                    d = r.content
                    d = gzip.decompress(d) if d[:2] == b'\x1f\x8b' else d
                open(fn + '.t', 'wb').write(d)
                os.replace(fn + '.t', fn)
        with ThreadPoolExecutor(6) as ex:
            list(ex.map(one, places))
        print('done', len(os.listdir('raw')), round(sum((os.path.getsize('raw/' + f) for f in os.listdir('raw'))) / 1000000.0), 'MB unpacked', round(time.time() - t0), 's')
