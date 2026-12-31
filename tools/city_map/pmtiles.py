"""Reads single tiles out of a remote PMTiles file."""
import requests, struct, gzip, functools
s = requests.Session()

class PM:


    def __init__(p, url):
        p.url = url
        h = p.get(0, 127)
        assert h[:7] == b'PMTiles'
        p.root, p.rl, p.meta, p.ml, p.leaf, p.ll, p.data, p.dl = struct.unpack('<8Q', h[8:72])
        p.ic, p.tc, p.tt, p.minz, p.maxz = h[97:102]


    def get(p, o, n):
        r = s.get(p.url, headers={'Range': f'bytes={o}-{o + n - 1}'}, timeout=60)
        r.raise_for_status()
        return r.content


    def metadata(p):
        return gzip.decompress(p.get(p.meta, p.ml))

    @functools.lru_cache(None)

    def dir(p, o, n):
        b = gzip.decompress(p.get(o, n))
        i = 0

        def v():
            nonlocal i
            x = k = 0
            while True:
                c = b[i]
                i += 1
                x |= (c & 127) << k
                k += 7
                if c < 128:
                    return x
        n = v()
        ids = []
        last = 0
        for _ in range(n):
            last += v()
            ids.append(last)
        run = [v() for _ in range(n)]
        ln = [v() for _ in range(n)]
        off = []
        for k in range(n):
            x = v()
            off.append(off[-1] + ln[k - 1] if x == 0 and k else x - 1)
        return list(zip(ids, run, ln, off))


    def find(p, z, x, y):
        t = tid(z, x, y)
        o, n = (p.root, p.rl)
        for _ in range(4):
            e = None
            for r in p.dir(o, n):
                if r[0] <= t:
                    e = r
                else:
                    break
            if not e:
                return None
            if e[1] == 0:
                o, n = (p.leaf + e[3], e[2])
                continue
            return (p.data + e[3], e[2]) if t < e[0] + e[1] else None


    def tile(p, z, x, y):
        f = p.find(z, x, y)
        if not f:
            return b''
        b = p.get(*f)
        return gzip.decompress(b) if p.tc == 2 else b

def tid(z, x, y):
    a = ((1 << 2 * z) - 1) // 3
    n = 1 << z
    d = 0
    s_ = n >> 1
    while s_:
        rx = 1 if x & s_ else 0
        ry = 1 if y & s_ else 0
        d += s_ * s_ * (3 * rx ^ ry)
        if ry == 0:
            if rx:
                x, y = (s_ - 1 - (x & s_ - 1), s_ - 1 - (y & s_ - 1))
            else:
                x, y = (x & s_ - 1, y & s_ - 1)
            x, y = (y, x)
        else:
            x &= s_ - 1
            y &= s_ - 1
        s_ >>= 1
    return a + d
