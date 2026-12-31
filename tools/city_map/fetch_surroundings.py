"""The land around the city (zoom 12), seen towards the horizon, and the letters of the labels."""
import requests, gzip, os
from concurrent.futures import ThreadPoolExecutor
from fetch_city import xy
u = requests.get('https://tiles.openfreemap.org/planet', timeout=30).json()['tiles'][0]
a, d = xy(72.55, 33.38, 12)
c, b = xy(73.65, 34.12, 12)

def one(t):
    r = requests.get(u.format(z=12, x=t[0], y=t[1]), timeout=40)
    r.raise_for_status()
    x = r.content
    open(f'raw/w_{t[0]}_{t[1]}.pbf', 'wb').write(gzip.decompress(x) if x[:2] == b'\x1f\x8b' else x)
T = [(x, y) for x in range(a, c + 1) for y in range(b, d + 1)]
with ThreadPoolExecutor(6) as ex:
    list(ex.map(one, T))
for f in ('Noto Sans Regular', 'Noto Sans Bold'):
    r = requests.get(f'https://tiles.openfreemap.org/fonts/{f}/0-255.pbf', timeout=30)
    r.raise_for_status()
    open(f'raw/{f}.pbf', 'wb').write(r.content)
    print(f, len(r.content))
print(len(T), 'outer tiles')
