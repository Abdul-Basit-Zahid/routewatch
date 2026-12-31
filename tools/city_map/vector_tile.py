"""Just enough of the vector tile format to read a tile and write one."""
import struct

def _v(b, i):
    x = k = 0
    while True:
        c = b[i]
        i += 1
        x |= (c & 127) << k
        k += 7
        if c < 128:
            return (x, i)

def fields(b):
    i = 0
    while i < len(b):
        t, i = _v(b, i)
        w = t & 7
        if w == 0:
            x, i = _v(b, i)
        elif w == 2:
            n, i = _v(b, i)
            x = b[i:i + n]
            i += n
        elif w == 5:
            x = b[i:i + 4]
            i += 4
        else:
            x = b[i:i + 8]
            i += 8
        yield (t >> 3, x)

def ints(b):
    i = 0
    o = []
    while i < len(b):
        x, i = _v(b, i)
        o.append(x)
    return o

def value(b):
    for f, x in fields(b):
        if f == 1:
            return x.decode('utf8')
        if f == 2:
            return struct.unpack('<f', x)[0]
        if f == 3:
            return struct.unpack('<d', x)[0]
        if f == 6:
            return x >> 1 ^ -(x & 1)
        return x if f < 7 else bool(x)

def read(b):
    """{layer: (extent, [(id, type, {key: value}, [[(x, y), ...], ...])])}"""
    out = {}
    for f, l in fields(b):
        if f != 3:
            continue
        keys = []
        vals = []
        feats = []
        name = ''
        ext = 4096
        for g, x in fields(l):
            if g == 1:
                name = x.decode()
            elif g == 2:
                feats.append(x)
            elif g == 3:
                keys.append(x.decode())
            elif g == 4:
                vals.append(value(x))
            elif g == 5:
                ext = x
        res = []
        for ft in feats:
            fid = 0
            typ = 0
            tags = []
            geo = []
            for g, x in fields(ft):
                if g == 1:
                    fid = x
                elif g == 2:
                    tags = ints(x)
                elif g == 3:
                    typ = x
                elif g == 4:
                    geo = ints(x)
            parts = []
            i = cx = cy = 0
            while i < len(geo):
                c = geo[i] & 7
                n = geo[i] >> 3
                i += 1
                if c == 7:
                    continue
                for _ in range(n):
                    a, d = (geo[i], geo[i + 1])
                    i += 2
                    cx += a >> 1 ^ -(a & 1)
                    cy += d >> 1 ^ -(d & 1)
                    if c == 1:
                        parts.append([])
                    parts[-1].append((cx, cy))
            res.append((fid, typ, {keys[a]: vals[b] for a, b in zip(tags[::2], tags[1::2])}, parts))
        out[name] = (ext, res)
    return out

def _w(x):
    o = bytearray()
    while x > 127:
        o.append(x & 127 | 128)
        x >>= 7
    o.append(x)
    return bytes(o)

def _f(n, b):
    return _w(n << 3 | 2) + _w(len(b)) + b

def _i(n, x):
    return _w(n << 3) + _w(x)
z = lambda n: n << 1 ^ n >> 31

def write(layers, ext=4096):
    """layers: {name: [(id, type, {key: value}, parts)]}"""
    out = b''
    for name, feats in layers.items():
        keys = {}
        vals = {}
        body = []
        for fid, typ, props, parts in feats:
            tags = []
            for k, v in props.items():
                tags += [keys.setdefault(k, len(keys)), vals.setdefault(v, len(vals))]
            geo = []
            cx = cy = 0
            for p in parts:
                for j, (x, y) in enumerate(p):
                    if j == 0:
                        geo.append(1 << 3 | 1)
                    elif j == 1:
                        geo.append(len(p) - 1 << 3 | 2)
                    geo += [z(x - cx), z(y - cy)]
                    cx, cy = (x, y)
                if typ == 3:
                    geo.append(1 << 3 | 7)
            body.append(_f(2, (_i(1, fid) if fid else b'') + _f(2, b''.join(map(_w, tags))) + _i(3, typ) + _f(4, b''.join(map(_w, geo)))))
        if body:
            enc = lambda v: _f(1, v.encode()) if isinstance(v, str) else _i(5, int(v))
            out += _f(3, _i(15, 2) + _f(1, name.encode()) + b''.join(body) + b''.join((_f(3, k.encode()) for k in keys)) + b''.join((_f(4, enc(v)) for v in vals)) + _i(5, ext))
    return out
