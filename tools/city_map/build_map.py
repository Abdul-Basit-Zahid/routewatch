"""Makes assets/map/islamabad.pmtiles: the streets, buildings, parks and names of the city for zoom 10 to 14."""
import collections, gzip, math, os, struct, sys, time
from vector_tile import read, write
from fetch_city import xy, T
from pmtiles import tid
M = 0.4968
INNER = set(T)

def world(lon, lat):
    n = 4096 << 14
    r = math.radians(lat)
    return ((lon + 180) / 360 * n, (1 - math.asinh(math.tan(r)) / math.pi) / 2 * n)
MODELS = [(*world(73.0373, 33.7289), 120), (*world(73.0688, 33.693), 80), (*world(73.0499, 33.7072), 110)]
JA, JB = (world(73.047, 33.7043), world(73.0905, 33.728))

def off_avenue(x, y):
    dx, dy = (JB[0] - JA[0], JB[1] - JA[1])
    t = max(0, min(1, ((x - JA[0]) * dx + (y - JA[1]) * dy) / (dx * dx + dy * dy)))
    return math.hypot(x - JA[0] - t * dx, y - JA[1] - t * dy) * M

def area(p):
    return abs(sum((a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1])))) / 2 * M * M

def height(p, m2, cx, cy):
    """The real height where the map knows it, otherwise an estimate from the size of the ground plan."""
    if p.get('height'):
        return p['height']
    if p.get('num_floors'):
        return p['num_floors'] * 3.3
    r = (int(cx) * 7919 ^ int(cy) * 104729) % 100 / 100
    if m2 > 500 and off_avenue(cx, cy) < 230:
        return 22 + r * 32
    if m2 < 70:
        return 3.5 + r * 1.5
    if m2 < 450:
        return 6.5 + r * 4
    if m2 < 1500:
        return 9 + r * 8
    return 10 + r * 8
ROADS = {'motorway': 3, 'trunk': 3, 'primary': 3, 'secondary': 2, 'tertiary': 2, 'minor': 1, 'service': 0, 'path': -1, 'track': -1}

def latin(p):
    for k in ('name:en', 'name:latin', 'name'):
        if p.get(k) and all((ord(c) < 256 for c in p[k])):
            return p[k]

def simple(pts, tol):
    """Douglas-Peucker: leaves out points that change the line by less than [tol]."""
    if len(pts) < 3:
        return pts
    keep = {0, len(pts) - 1}
    st = [(0, len(pts) - 1)]
    while st:
        a, b = st.pop()
        (x1, y1), (x2, y2) = (pts[a], pts[b])
        L = math.hypot(x2 - x1, y2 - y1)
        best = tol
        k = None
        for i in range(a + 1, b):
            x, y = pts[i]
            d = abs((x2 - x1) * (y1 - y) - (x1 - x) * (y2 - y1)) / L if L else math.hypot(x - x1, y - y1)
            if d > best:
                best = d
                k = i
        if k:
            keep.add(k)
            st += [(a, k), (k, b)]
    return [pts[i] for i in sorted(keep)]

def land(layers):
    """Roads, parks, water and names of one source tile, with only what the map draws."""
    out = collections.defaultdict(list)
    for i, t, p, g in layers.get('landcover', (0, []))[1]:
        if p.get('class') in ('wood', 'grass', 'farmland'):
            out['land'].append((3, {'kind': p['class']}, g))
    for i, t, p, g in layers.get('park', (0, []))[1]:
        if t == 3:
            out['land'].append((3, {'kind': 'park'}, g))
    for i, t, p, g in layers.get('landuse', (0, []))[1]:
        k = p.get('class')
        if k in ('pitch', 'cemetery', 'playground', 'stadium', 'school', 'university', 'college', 'hospital'):
            out['land'].append((3, {'kind': 'campus' if k in ('school', 'university', 'college', 'hospital') else 'park'}, g))
    for i, t, p, g in layers.get('water', (0, []))[1]:
        out['water'].append((3, {}, g))
    for i, t, p, g in layers.get('waterway', (0, []))[1]:
        out['stream'].append((2, {}, g))
    for i, t, p, g in layers.get('transportation', (0, []))[1]:
        if t == 2 and p.get('class') in ROADS:
            out['road'].append((2, {'size': ROADS[p['class']] + 1}, g))
    for i, t, p, g in layers.get('transportation_name', (0, []))[1]:
        if p.get('class') not in ('path', 'track') and (n := latin(p)):
            out['street_name'].append((2, {'name': n}, g))
    for i, t, p, g in layers.get('place', (0, []))[1]:
        if p.get('class') in ('city', 'town', 'suburb', 'neighbourhood', 'quarter') and (n := latin(p)) and ('Slum' not in n):
            out['place'].append((1, {'name': n, 'size': {'city': 3, 'town': 3, 'suburb': 2}.get(p['class'], 1)}, g))
    return out
tiles = {}

def add(z, x, y, layer, f):
    tiles.setdefault((z, x, y), collections.defaultdict(list))[layer].append((0, *f))

def scaled(z, x, y, tz, f, tol):
    """[f] of tile z/x/y as part of its parent at zoom tz."""
    t, p, g = f
    k = z - tz
    ox, oy = ((x - (x >> k << k)) * 4096, (y - (y >> k << k)) * 4096)
    out = []
    for part in g:
        q = []
        for a, b in part:
            c = (a + ox >> k, b + oy >> k)
            if not q or q[-1] != c:
                q.append(c)
        if t != 1:
            q = simple(q, tol)
        if len(q) >= (1, 2, 4)[t - 1]:
            out.append(q)
    return (t, p, out) if out else None
SHOW = {'road': {10: 2, 11: 2, 12: 1, 13: 1}, 'street_name': {}, 'stream': {12: 0, 13: 0}, 'place': {10: 3, 11: 2, 12: 1, 13: 1}}
BIG = {13: 80, 12: 300, 11: 1000}
n = 0
t0 = time.time()
for x, y in T:
    for layer, fs in land(read(open(f'raw/m_{x}_{y}.pbf', 'rb').read())).items():
        for f in fs:
            add(14, x, y, layer, f)
            for z in (13, 12, 11, 10):
                if layer in SHOW and f[1].get('size', 9) < SHOW[layer].get(z, 99):
                    continue
                k = 14 - z
                if f[0] == 1 and (not (0 <= f[2][0][0][0] < 4096 and 0 <= f[2][0][0][1] < 4096)):
                    continue
                if (s := scaled(14, x, y, z, f, 1.5 if f[0] == 2 else 2.5)):
                    add(z, x >> k, y >> k, layer, s)
    seen = read(open(f'raw/b_{x}_{y}.pbf', 'rb').read()).get('building', (0, []))[1]
    for i, t, p, g in seen:
        if t != 3 or p.get('is_underground'):
            continue
        o = g[0]
        cx = sum((a for a, _ in o)) / len(o)
        cy = sum((b for _, b in o)) / len(o)
        if not (0 <= cx < 4096 and 0 <= cy < 4096):
            continue
        m2 = area(o)
        if m2 < 28:
            continue
        wx, wy = (x * 4096 + cx, y * 4096 + cy)
        if any((math.hypot(wx - a, wy - b) * M < r for a, b, r in MODELS)):
            continue
        n += 1
        f = (3, {'h': round(height(p, m2, wx, wy))}, [simple(o + o[:1], 1.2)[:-1]] if len(o) > 4 else [o])
        if len(f[2][0]) < 3:
            continue
        add(14, x, y, 'building', f)
        for z, least in BIG.items():
            if m2 >= least or f[1]['h'] >= 25:
                if (s := scaled(14, x, y, z, f, 0.8)):
                    add(z, x >> 14 - z, y >> 14 - z, 'building', s)
for name in os.listdir('raw'):
    if name[0] != 'w':
        continue
    x, y = map(int, name[2:-4].split('_'))
    if any(((a, b) in INNER for a in range(x * 4, x * 4 + 4) for b in range(y * 4, y * 4 + 4))):
        continue
    for layer, fs in land(read(open('raw/' + name, 'rb').read())).items():
        if layer in ('street_name', 'place'):
            continue
        for f in fs:
            for z in (12, 11, 10):
                if layer == 'road' and f[1]['size'] < 3:
                    continue
                if (s := scaled(12, x, y, z, f, 2)):
                    add(z, x >> 12 - z, y >> 12 - z, layer, s)
print(n, 'buildings', round(time.time() - t0), 's')
ORDER = ['land', 'water', 'stream', 'road', 'street_name', 'building', 'place']
data = {}
for (z, x, y), ls in tiles.items():
    data[tid(z, x, y)] = ((z, x, y), gzip.compress(write({k: ls[k] for k in ORDER if k in ls}), 9))
size = collections.Counter()
for (z, _, _), b in data.values():
    size[z] += len(b)
print({z: round(s / 1000000.0, 2) for z, s in sorted(size.items())}, 'MB; biggest tile', max(((len(b), t) for t, b in data.values())))

def varint(x):
    o = bytearray()
    while x > 127:
        o.append(x & 127 | 128)
        x >>= 7
    o.append(x)
    return bytes(o)
ids = sorted(data)
body = b''
off = []
for i in ids:
    off.append(len(body))
    body += data[i][1]
d = varint(len(ids)) + b''.join((varint(b - a) for a, b in zip([0] + ids, ids))) + b''.join((varint(1) for _ in ids)) + b''.join((varint(len(data[i][1])) for i in ids)) + b''.join((varint(0 if k else 1) for k in range(len(ids))))
d = gzip.compress(d, 9)
assert len(d) < 16000
import json
meta = gzip.compress(json.dumps({'name': 'Islamabad', 'attribution': 'OpenStreetMap, OpenMapTiles, Overture Maps', 'vector_layers': [{'id': l, 'fields': {}} for l in ORDER]}).encode())
e = lambda v: int(v * 10000000.0)
head = b'PMTiles\x03' + struct.pack('<8Q', 127, len(d), 127 + len(d), len(meta), 127 + len(d) + len(meta), 0, 127 + len(d) + len(meta), len(body)) + struct.pack('<3Q', len(ids), len(ids), len(ids)) + bytes([1, 2, 2, 1, 10, 14]) + struct.pack('<4i', e(72.55), e(33.38), e(73.65), e(34.12)) + bytes([12]) + struct.pack('<2i', e(73.05), e(33.69))
assert len(head) == 127
open('islamabad.pmtiles', 'wb').write(head + d + meta + body)
print(round((127 + len(d) + len(meta) + len(body)) / 1000000.0, 1), 'MB file', round(time.time() - t0), 's')
