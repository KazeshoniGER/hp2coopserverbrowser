"""Draconia Malfoy, fully self-made model (geometry and textures are ours).

Usage:
    python -I make_draconia_custom.py <skHarryMesh.psk> <output folder>
        [<skDracoMesh.psk> <skDracoTex2.bmp>]

With Draco's files the head is Draco's head from the player's own game,
reshaped and repainted with feminine features (narrower jaw, slightly
pointed chin, lashes, fuller lips, thin brows, green eyes). Without them a
simple painted head is used.

Only the skeleton (bone names and rest pose) is read from the player's own
skHarryMesh.psk, so the model can use Harry's animations, including the
robe bones that swing when walking. Everything else is generated here:
body, head, long straight hair built from strands, Slytherin uniform and all
textures. Output: <out>/Models/skDraconia2.psk and
<out>/Textures/skDraconia2Tex0..3.bmp.

Coordinates (Unreal): X forward (face), Y left, Z up, feet at Z=0.
Only Python's standard library is used.
"""
import math
import os
import random
import struct
import sys

# ------------------------------------------------------------ skeleton ---


def read_chunks(data):
    o, ch = 0, {}
    while o + 32 <= len(data):
        name = data[o:o + 20].split(b'\0')[0].decode('latin-1')
        flags, size, count = struct.unpack_from('<iii', data, o + 20)
        ch[name] = (o + 32, size, count, flags)
        o += 32 + size * count
    return ch


def qmul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by,
            aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw,
            aw * bw - ax * bx - ay * by - az * bz)


def qrot(q, v):
    x, y, z, w = q
    t = qmul(qmul(q, (v[0], v[1], v[2], 0.0)), (-x, -y, -z, w))
    return t[:3]


class Skeleton:
    def __init__(self, path):
        self.data = open(path, 'rb').read()
        self.ch = read_chunks(self.data)
        bo, bs, bc, _ = self.ch['REFSKELT']
        self.names, world = [], []
        for i in range(bc):
            p = bo + i * bs
            name = self.data[p:p + 64].split(b'\0')[0].decode('latin-1')
            _, _, parent = struct.unpack_from('<iii', self.data, p + 64)
            q = struct.unpack_from('<ffff', self.data, p + 76)
            pos = struct.unpack_from('<fff', self.data, p + 92)
            if i == 0:
                world.append((q, pos))
            else:
                pq, pp = world[parent]
                qc = (-q[0], -q[1], -q[2], q[3])
                world.append((qmul(pq, qc), tuple(a + b for a, b in zip(pp, qrot(pq, pos)))))
            self.names.append(name)
        self.pos = [w[1] for w in world]
        self.index = {n.lower(): i for i, n in enumerate(self.names)}

    def bone(self, name):
        i = self.index.get(name.lower())
        if i is None:
            raise SystemExit('bone %r not in skeleton (is this skHarryMesh.psk?)' % name)
        return i

    def at(self, name):
        return self.pos[self.bone(name)]

    def refskelt(self):
        bo, bs, bc, flags = self.ch['REFSKELT']
        return self.data[bo:bo + bs * bc], bs, bc, flags

# ---------------------------------------------------------------- math ---


def add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def mul(a, s): return (a[0] * s, a[1] * s, a[2] * s)
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def norm(a):
    l = math.sqrt(dot(a, a)) or 1.0
    return (a[0] / l, a[1] / l, a[2] / l)


def lerp(a, b, t):
    return a + (b - a) * t


def lerp3(a, b, t):
    return (lerp(a[0], b[0], t), lerp(a[1], b[1], t), lerp(a[2], b[2], t))


def clamp(x, a=0.0, b=1.0):
    return a if x < a else b if x > b else x


def smooth(e0, e1, x):
    t = clamp((x - e0) / (e1 - e0))
    return t * t * (3 - 2 * t)


def keyframes(keys, z):
    """keys: [(z, v1, v2, ...)] sorted by z descending; linear interpolation."""
    if z >= keys[0][0]:
        return keys[0][1:]
    for a, b in zip(keys, keys[1:]):
        if a[0] >= z >= b[0]:
            t = (a[0] - z) / (a[0] - b[0])
            return tuple(lerp(x, y, t) for x, y in zip(a[1:], b[1:]))
    return keys[-1][1:]


def bezier(p0, p1, p2, p3, t):
    u = 1 - t
    return add(add(mul(p0, u * u * u), mul(p1, 3 * u * u * t)),
               add(mul(p2, 3 * u * t * t), mul(p3, t * t * t)))

# ---------------------------------------------------------------- mesh ---


class Mesh:
    def __init__(self, skel):
        self.skel = skel
        self.points, self.weights = [], []
        self.wedges, self.faces = [], []

    def point(self, p, weights):
        tot = sum(w for _, w in weights) or 1.0
        merged = {}
        for b, w in weights:
            if w > 0.001:
                i = self.skel.bone(b) if isinstance(b, str) else b
                merged[i] = merged.get(i, 0) + w / tot
        self.points.append(p)
        self.weights.append(sorted(merged.items()))
        return len(self.points) - 1

    def wedge(self, pi, u, v, mat):
        self.wedges.append((pi, u, v, mat))
        return len(self.wedges) - 1

    def tri(self, w0, w1, w2, mat, outward, group=1):
        """outward: direction the visible side faces (None = both sides)."""
        p0, p1, p2 = (self.points[self.wedges[w][0]] for w in (w0, w1, w2))
        n = cross(sub(p1, p0), sub(p2, p0))
        if dot(n, n) < 1e-10:
            return
        if outward is None:
            self.faces.append((w0, w1, w2, mat, group))
            self.faces.append((w0, w2, w1, mat, group))
            return
        # Unreal: the visible side is clockwise, i.e. n . outward < 0 here.
        if dot(n, outward) > 0:
            w1, w2 = w2, w1
        self.faces.append((w0, w1, w2, mat, group))

    def grid(self, P, UV, mat, out_fn, closed=False, group=1):
        """P: rows of point indices; UV: rows of (u, v), one more column
        than P when closed (seam). out_fn(centroid) -> outward or None."""
        rows, cols = len(P), len(P[0])
        W = []
        for r in range(rows):
            line = []
            for c in range(len(UV[r])):
                line.append(self.wedge(P[r][c % cols], UV[r][c][0], UV[r][c][1], mat))
            W.append(line)
        ccount = cols if closed else cols - 1
        for r in range(rows - 1):
            for c in range(ccount):
                a, b = W[r][c], W[r][c + 1]
                d, e = W[r + 1][c], W[r + 1][c + 1]
                pa = [self.points[self.wedges[x][0]] for x in (a, b, d, e)]
                cen = mul(add(add(pa[0], pa[1]), add(pa[2], pa[3])), 0.25)
                out = out_fn(cen)
                self.tri(a, b, e, mat, out, group)
                self.tri(a, e, d, mat, out, group)
        return W

    def inset(self, P, out_fn, d=0.12):
        """Copy of the grid P moved inward by d (for linings, so the
        inside never fights with the outside for the same depth)."""
        Q = []
        for row in P:
            q = []
            for pi in row:
                p = self.points[pi]
                o = out_fn(p)
                p2 = sub(p, mul(norm(o), d)) if o is not None and dot(o, o) > 1e-8 else p
                self.points.append(p2)
                self.weights.append(list(self.weights[pi]))
                q.append(len(self.points) - 1)
            Q.append(q)
        return Q

    def write(self, path, mats, flags_by_mat):
        skel_bytes, bs, bc, sflags = self.skel.refskelt()
        hdr = self.skel.ch
        out = bytearray()

        def chunk(name, size, count, payload):
            flags = hdr.get(name, (0, 0, 0, 1999801))[3]
            out.extend(name.encode('latin-1').ljust(20, b'\0'))
            out.extend(struct.pack('<iii', flags, size, count))
            out.extend(payload)

        chunk('ACTRHEAD', 0, 0, b'')
        chunk('PNTS0000', 12, len(self.points), b''.join(struct.pack('<fff', *p) for p in self.points))
        if len(self.wedges) > 65535 or len(self.points) > 65535:
            raise SystemExit('model too large')
        chunk('VTXW0000', 16, len(self.wedges), b''.join(
            struct.pack('<HHffBBH', p, 0, u, v, m, 0, 0) for p, u, v, m in self.wedges))
        chunk('FACE0000', 12, len(self.faces), b''.join(
            struct.pack('<HHHBBi', a, b, c, m, 0, g) for a, b, c, m, g in self.faces))
        mat = b''
        for i, name in enumerate(mats):
            mat += name.encode('latin-1').ljust(64, b'\0') + struct.pack('<6i', i, flags_by_mat[i], 0, 0, 1, 0)
        chunk('MATT0000', 88, len(mats), mat)
        chunk('REFSKELT', bs, bc, skel_bytes)
        raw = []
        for pi, ws in enumerate(self.weights):
            for b, w in ws:
                raw.append(struct.pack('<fii', w, pi, b))
        chunk('RAWWEIGHTS', 12, len(raw), b''.join(raw))
        with open(path, 'wb') as f:
            f.write(out)

# ------------------------------------------------------------- texture ---


class Canvas:
    def __init__(self, w, h, color):
        self.w, self.h = w, h
        self.px = [[list(color) for _ in range(w)] for _ in range(h)]

    def blend(self, x, y, c, a):
        if 0 <= x < self.w and 0 <= y < self.h and a > 0:
            p = self.px[y][x]
            a = min(1.0, a)
            for k in range(3):
                p[k] = p[k] * (1 - a) + c[k] * a

    def rect(self, x0, y0, x1, y1, c, a=1.0):
        for y in range(max(0, int(y0)), min(self.h, int(math.ceil(y1)))):
            for x in range(max(0, int(x0)), min(self.w, int(math.ceil(x1)))):
                self.blend(x, y, c, a)

    def ellipse(self, cx, cy, rx, ry, c, a=1.0, soft=1.0):
        for y in range(int(cy - ry - 2), int(cy + ry + 3)):
            for x in range(int(cx - rx - 2), int(cx + rx + 3)):
                d = math.sqrt(((x + .5 - cx) / rx) ** 2 + ((y + .5 - cy) / ry) ** 2)
                if d < 1 + soft / max(rx, ry):
                    edge = clamp((1 - d) * max(rx, ry) / soft + 0.5)
                    self.blend(x, y, c, a * edge)

    def line(self, x0, y0, x1, y1, c, width=1.0, a=1.0):
        n = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
        for i in range(n + 1):
            t = i / n
            self.ellipse(lerp(x0, x1, t), lerp(y0, y1, t), width / 2, width / 2, c, a / 2, 0.8)

    def shade(self, fn):
        for y in range(self.h):
            for x in range(self.w):
                f = fn(x, y)
                if f != 1.0:
                    p = self.px[y][x]
                    for k in range(3):
                        p[k] = p[k] * f

    def save(self, path):
        row = (self.w * 3 + 3) & ~3
        out = bytearray(b'BM' + struct.pack('<IHHI', 54 + row * self.h, 0, 0, 54))
        out += struct.pack('<IiiHHIIiiII', 40, self.w, self.h, 1, 24, 0, row * self.h, 2835, 2835, 0, 0)
        for y in range(self.h - 1, -1, -1):
            line = bytearray()
            for r, g, b in self.px[y]:
                line += bytes((int(clamp(b, 0, 255)), int(clamp(g, 0, 255)), int(clamp(r, 0, 255))))
            out += line + b'\0' * (row - self.w * 3)
        with open(path, 'wb') as f:
            f.write(out)


def noise1(seed, n=6):
    rnd = random.Random(seed)
    waves = [(rnd.uniform(1, 9) * (i + 1), rnd.uniform(0, 6.3), 1.0 / (i + 1)) for i in range(n)]
    tot = sum(a for _, _, a in waves)
    return lambda x: sum(a * math.sin(f * x + p) for f, p, a in waves) / tot

# ---------------------------------------------------------- the model ---


SKIN = (246, 220, 203)
BLOND = (240, 230, 198)
ROBE = (24, 25, 30)
LINING = (16, 92, 52)
GREEN = (22, 118, 64)
SILVER = (196, 200, 206)
VEST = (126, 129, 134)
SKIRT = (84, 86, 93)
TIGHTS = (42, 42, 48)
SHOE = (16, 16, 18)

M_BODY, M_ROBE, M_HAIR, M_UNIFORM, M_FACE = 0, 1, 2, 3, 4

# Head shape (Harry's skeleton: head bone at Z=68, face front at X~7.8).
HEAD_C = (1.4, 0.0, 73.2)
HEAD_RXF, HEAD_RXB, HEAD_RY, HEAD_RZT, HEAD_RZB = 6.3, 5.9, 4.9, 6.6, 6.9


def use_draco_head_shape():
    """Scalp ellipsoid that encloses Draco's (scaled) head."""
    global HEAD_C, HEAD_RXF, HEAD_RXB, HEAD_RY, HEAD_RZT, HEAD_RZB
    HEAD_C = (0.8, 0.0, 73.6)
    HEAD_RXF, HEAD_RXB, HEAD_RY, HEAD_RZT, HEAD_RZB = 6.3, 6.6, 5.45, 7.3, 6.9


DRACO_SCALE = 0.88


def add_draco_head(m, skel, psk):
    """Draco's head (material 2 of skDracoMesh) moved onto Harry's head bone,
    with a narrower jaw and a slightly pointed chin. Face bones are matched by
    name, so Harry's talking animations still move the mouth."""
    dsk = Skeleton(psk)
    d, ch = dsk.data, dsk.ch
    po, _, pc, _ = ch['PNTS0000']
    wo, ws, wc, _ = ch['VTXW0000']
    fo, fs, fc, _ = ch['FACE0000']
    ro, rs, rc, _ = ch['RAWWEIGHTS']
    P = [struct.unpack_from('<fff', d, po + i * 12) for i in range(pc)]
    W = [struct.unpack_from('<HHffB', d, wo + i * ws) for i in range(wc)]
    F = [struct.unpack_from('<HHHB', d, fo + i * fs) for i in range(fc)]
    infl = {}
    for i in range(rc):
        w, pi, b = struct.unpack_from('<fii', d, ro + i * rs)
        infl.setdefault(pi, []).append((dsk.names[b], w))
    hb_d = dsk.at('bip01 Head')
    hb_h = skel.at('bip01 Head')
    faces = [f for f in F if f[3] == 2]
    used = sorted(set(W[w][0] for f in faces for w in f[:3]))
    remap = {}
    for pi in used:
        p = tuple(hb_h[k] + (P[pi][k] - hb_d[k]) * DRACO_SCALE for k in range(3))
        x, y, z = p
        if x > 0.0:   # feminine lower face: narrower jaw, softer, pointed chin
            t = smooth(72.6, 66.8, z)
            y *= 1 - 0.08 * t
            chin = smooth(69.6, 67.2, z) * (1 - min(1.0, abs(y) / 2.6))
            z -= 0.18 * chin
            x += 0.08 * chin
            if z > 70.8 and z < 72.8 and x > 6.6 and abs(y) < 1.2:
                x -= 0.25                                   # smaller nose
        else:
            y *= 1 - 0.03 * smooth(72.0, 67.0, z)
        ws_ = []
        for bname, w in infl.get(pi, [('bip01 Head', 1.0)]):
            ws_.append((bname if bname.lower() in skel.index else 'bip01 Head', w))
        remap[pi] = m.point((x, y, z), ws_)
    wmap = {}
    for f in faces:
        ids = []
        for w in f[:3]:
            if w not in wmap:
                wmap[w] = m.wedge(remap[W[w][0]], W[w][2], W[w][3], M_FACE)
            ids.append(wmap[w])
        m.faces.append((ids[0], ids[1], ids[2], M_FACE, 3))


def head_radius(theta, z):
    """Horizontal radii of the head at height z (theta: 0 = front)."""
    dz = z - HEAD_C[2]
    if dz >= 0:
        k = math.sqrt(max(0.0, 1 - (dz / HEAD_RZT) ** 2))
        jaw = 1.0
    else:
        k = math.sqrt(max(0.0, 1 - (dz / HEAD_RZB) ** 2))
        jaw = 1 - 0.28 * (-dz / HEAD_RZB) ** 2
    rx = (HEAD_RXF if math.cos(theta) > 0 else HEAD_RXB) * k
    ry = HEAD_RY * k * jaw
    if math.cos(theta) > 0:
        rx *= 1 - 0.12 * (max(0.0, -dz) / HEAD_RZB) ** 2
    return rx, ry


def head_uv(theta, z):
    """Head texture: front +-60 deg gets most of the width (Tex0 0..256 x 0..176)."""
    a = math.degrees(theta)
    if abs(a) <= 60:
        u = 128 + a / 60 * 96
    else:
        u = 128 + math.copysign(96 + (abs(a) - 60) / 120 * 31.5, a)
    v = (HEAD_C[2] + HEAD_RZT - z) / (HEAD_RZT + HEAD_RZB) * 176
    return u / 256, clamp(v, 0, 175.5) / 256


def build(skel, out, draco=None):
    m = Mesh(skel)
    S = skel.at

    # ---- head ----------------------------------------------------------
    if draco:
        add_draco_head(m, skel, draco[0])
    segs, rings = 28, 18
    P, UV = [], []
    for r in range(rings + 1):
        phi = math.pi * (0.0005 + 0.999 * r / rings)
        z = HEAD_C[2] + math.cos(phi) * (HEAD_RZT if phi < math.pi / 2 else HEAD_RZB)
        row, uvr = [], []
        for c in range(segs + 1):
            th = -math.pi + 2 * math.pi * c / segs
            if c < segs:
                rx, ry = head_radius(th, z)
                rr = 1.0
                # nose
                rr += 0.16 * math.exp(-(math.degrees(th) / 7.5) ** 2 - ((z - 71.2) / 1.0) ** 2)
                x = HEAD_C[0] + rx * rr * math.cos(th)
                y = HEAD_C[1] + ry * math.sin(th)
                hw = smooth(66.0, 69.0, z)
                row.append(m.point((x, y, z), [('bip01 Head', hw), ('bip01 Neck', 1 - hw)]))
            uvr.append(head_uv(th if c < segs else math.pi, z))
        P.append(row)
        UV.append(uvr)
    if not draco:
        m.grid(P, UV, M_BODY, lambda c: sub(c, HEAD_C), closed=True)

    # ---- neck ----------------------------------------------------------
    P, UV = [], []
    for r, z in enumerate((61.0, 63.5, 66.0, 68.5)):
        row, uvr = [], []
        for c in range(13):
            th = 2 * math.pi * c / 12
            if c < 12:
                x, y = 0.3 + 2.1 * math.cos(th), 2.15 * math.sin(th)
                w = [('bip01 Spine2', 1 - smooth(61, 64, z)), ('bip01 Neck', smooth(61, 64, z) * (1 - smooth(66, 68.5, z))),
                     ('bip01 Head', smooth(66, 68.5, z))]
                row.append(m.point((x, y, z), w))
            uvr.append((0.06 + 0.3 * c / 12, 0.72 + 0.05 * r))
        P.append(row)
        UV.append(uvr)
    m.grid(P, UV, M_BODY, lambda c: (c[0] - 0.3, c[1], 0), closed=True)

    # ---- torso (vest and shirt, Tex3 top) ----------------------------------
    torso = [  # z, cx, rx front, rx back, ry  (Hermione-like build)
        (65.2, 0.1, 2.1, 2.2, 2.5),
        (63.6, -0.1, 2.9, 3.2, 5.2),
        (62.2, -0.2, 3.4, 3.6, 7.0),
        (59.5, 0.1, 4.2, 3.8, 6.6),
        (57.0, 0.3, 4.7, 3.8, 6.3),
        (55.0, 0.4, 4.9, 3.7, 6.0),
        (52.5, 0.3, 4.4, 3.6, 5.5),
        (49.5, 0.1, 3.9, 3.5, 5.1),
        (46.5, 0.0, 3.7, 3.5, 4.95),
        (43.0, -0.2, 4.1, 4.2, 5.9),
        (39.0, -0.2, 4.3, 4.5, 6.3)]
    segs = 32
    P, UV = [], []
    for z, cx, rxf, rxb, ry in torso:
        row, uvr = [], []
        for c in range(segs + 1):
            th = -math.pi + 2 * math.pi * c / segs
            if c < segs:
                rx = rxf if math.cos(th) > 0 else rxb
                x, y = cx + rx * math.cos(th), ry * math.sin(th)
                if math.cos(th) > 0:   # bust
                    for by in (2.5, -2.5):
                        x += 1.45 * math.cos(th) * math.exp(-((y - by) / 2.0) ** 2 - ((z - 55.6) / 2.4) ** 2)
                w = torso_weights(z, y)
                row.append(m.point((x, y, z), w))
            uvr.append((c / segs, clamp((66 - z) / 28 * 160, 0, 160) / 256))
        P.append(row)
        UV.append(uvr)
    m.grid(P, UV, M_UNIFORM, lambda c: (c[0], c[1], 0.15), closed=True)

    # ---- skirt (Tex3 bottom, pleated) ----------------------------------------
    skirt = [(46.5, 4.0, 5.3), (42.0, 4.9, 6.7), (37.0, 5.9, 7.7), (32.0, 6.8, 8.6), (28.5, 7.3, 9.1)]
    segs = 32
    P, UV = [], []
    for r, (z, rx, ry) in enumerate(skirt):
        row, uvr = [], []
        for c in range(segs + 1):
            th = -math.pi + 2 * math.pi * c / segs
            if c < segs:
                pleat = 1 + 0.06 * (r / 4) * math.cos(16 * th)
                x, y = -0.1 + rx * pleat * math.cos(th), ry * pleat * math.sin(th)
                side = smooth(-0.6, 0.6, math.sin(th))
                low = smooth(44, 30, z)
                w = [('bip01 Pelvis', 1 - 0.65 * low), ('bip01 L Thigh', 0.65 * low * side),
                     ('bip01 R Thigh', 0.65 * low * (1 - side))]
                row.append(m.point((x, y, z), w))
            uvr.append((c / segs, (160 + (46.5 - z) / 18 * 95) / 256))
        P.append(row)
        UV.append(uvr)
    m.grid(P, UV, M_UNIFORM, lambda c: (c[0] + 0.2, c[1], 0), closed=True)
    sk_out = lambda c: (c[0] + 0.2, c[1], 0)
    m.grid(m.inset(P, sk_out), [[(u, v) for u, v in r] for r in UV], M_UNIFORM,
           lambda c: mul(sk_out(c), -1), closed=True)   # inside

    # ---- legs and shoes ------------------------------------------------------
    for side in ('L', 'R'):
        build_leg(m, skel, side)

    # ---- arms: sleeves (robe) and hands --------------------------------------
    for side in ('L', 'R'):
        build_arm(m, skel, side)

    # ---- robe ----------------------------------------------------------------
    build_robe(m, skel)

    # ---- hair ----------------------------------------------------------------
    build_hair(m, skel)

    os.makedirs(os.path.join(out, 'Models'), exist_ok=True)
    os.makedirs(os.path.join(out, 'Textures'), exist_ok=True)
    mats = ['skDraconia2Tex0', 'skDraconia2Tex1', 'skDraconia2Tex2', 'skDraconia2Tex3']
    if draco:
        mats.append('skDraconia2Tex4')
        paint_face(draco[1], os.path.join(out, 'Textures', 'skDraconia2Tex4.bmp'))
    m.write(os.path.join(out, 'Models', 'skDraconia2.psk'), mats, [0] * len(mats))

    paint_body(os.path.join(out, 'Textures', 'skDraconia2Tex0.bmp'))
    paint_robe(os.path.join(out, 'Textures', 'skDraconia2Tex1.bmp'))
    paint_hair(os.path.join(out, 'Textures', 'skDraconia2Tex2.bmp'))
    paint_uniform(os.path.join(out, 'Textures', 'skDraconia2Tex3.bmp'))
    return m


def torso_weights(z, y):
    w = []
    sp = [('bip01 Pelvis', 40.0), ('bip01 Spine', 44.4), ('bip01 Spine1', 51.1), ('bip01 Spine2', 58.3), ('bip01 Neck', 65.0)]
    for (a, za), (b, zb) in zip(sp, sp[1:]):
        if za <= z <= zb:
            t = (z - za) / (zb - za)
            w = [(a, 1 - t), (b, t)]
            break
    if not w:
        w = [(sp[0][0], 1.0)] if z < 40 else [(sp[-1][0], 1.0)]
    if z > 58 and abs(y) > 3:
        k = 0.55 * smooth(3, 6.5, abs(y)) * smooth(58, 61, z)
        w = [(b, x * (1 - k)) for b, x in w] + [('bip01 %s Clavicle' % ('L' if y > 0 else 'R'), k)]
    return w


def ring_basis(direction):
    a = norm(direction)
    s = sub((1.0, 0, 0), mul(a, a[0]))
    if dot(s, s) < 1e-4:
        s = sub((0, 1.0, 0), mul(a, a[1]))
    s = norm(s)
    return a, s, cross(a, s)


def path_point(pts, t):
    """pts: polyline; t in 0..len-1."""
    i = min(int(t), len(pts) - 2)
    return lerp3(pts[i], pts[i + 1], t - i), i, t - i


def build_leg(m, skel, side):
    S = skel.at
    thigh, calf, foot = S('bip01 %s Thigh' % side), S('bip01 %s Calf' % side), S('bip01 %s Foot' % side)
    sgn = 1 if side == 'L' else -1
    keys = [(38.0, 3.3), (33.0, 3.15), (28.0, 2.8), (23.0, 2.15), (17.0, 2.45), (12.0, 2.15), (8.0, 1.65), (4.0, 1.45)]
    segs = 12
    P, UV = [], []
    for r, (z, rad) in enumerate(keys):
        if z >= calf[2]:
            t = (thigh[2] - z) / (thigh[2] - calf[2])
            c = lerp3(thigh, calf, t)
            w = [('bip01 %s Thigh' % side, 1 - smooth(0.85, 1.0, t)), ('bip01 %s Calf' % side, smooth(0.85, 1.0, t))]
        else:
            t = (calf[2] - z) / (calf[2] - foot[2])
            c = lerp3(calf, foot, t)
            w = [('bip01 %s Calf' % side, 1 - smooth(0.85, 1.0, t)), ('bip01 %s Foot' % side, smooth(0.85, 1.0, t))]
        c = (c[0] + 0.4, c[1], z)
        row, uvr = [], []
        for k in range(segs + 1):
            th = 2 * math.pi * k / segs
            if k < segs:
                row.append(m.point((c[0] + rad * math.cos(th), c[1] + rad * 0.95 * math.sin(th), z), w))
            uvr.append(((128 + 64 * k / segs) / 256, (176 + 80 * r / (len(keys) - 1)) / 256))
        P.append(row)
        UV.append(uvr)
    m.grid(P, UV, M_BODY, lambda cen: (cen[0] - foot[0] - 0.4, cen[1] - lerp(thigh[1], foot[1], 0.5), 0), closed=True)

    # Shoe: a rounded box along X from heel to toe.
    toe = S('bip01 %s Toe0' % side)
    y0 = foot[1] + 0.2 * sgn
    xs = [-3.0, -1.5, 1.0, 3.5, 6.0, 8.2, 9.3]
    P, UV = [], []
    for r, x in enumerate(xs):
        top = {-3.0: 3.7, -1.5: 4.8, 1.0: 4.5, 3.5: 3.0, 6.0: 2.6, 8.2: 2.1, 9.3: 1.3}[x]
        wid = {-3.0: 1.6, -1.5: 1.9, 1.0: 2.0, 3.5: 2.1, 6.0: 2.05, 8.2: 1.7, 9.3: 0.9}[x]
        w = [('bip01 %s Foot' % side, 1 - smooth(2.5, 5.0, x)), ('bip01 %s Toe0' % side, smooth(2.5, 5.0, x))]
        row, uvr = [], []
        for k in range(13):
            th = 2 * math.pi * k / 12
            if k < 12:
                cy, sz = math.sin(th), math.cos(th)
                yy = y0 + wid * (1.0 if cy > 0 else 1.0) * math.copysign(abs(cy) ** 0.6, cy)
                zz = top / 2 + top / 2 * math.copysign(abs(sz) ** 0.6, sz)
                row.append(m.point((x, yy, zz), w))
            uvr.append(((192 + 64 * k / 12) / 256, (176 + 80 * r / (len(xs) - 1)) / 256))
        P.append(row)
        UV.append(uvr)
    m.grid(P, UV, M_BODY, lambda cen: (0, cen[1] - y0, cen[2] - 1.8), closed=True)
    for r, sgnx in ((0, -1), (len(xs) - 1, 1)):   # end caps
        cen = (xs[r], y0, sum(m.points[p][2] for p in P[r]) / 12)
        ci = m.point(cen, m.weights[P[r][0]])
        cw = m.wedge(ci, 224 / 256, 216 / 256, M_BODY)
        for k in range(12):
            a = m.wedge(P[r][k], 224 / 256, 210 / 256, M_BODY)
            b = m.wedge(P[r][(k + 1) % 12], 226 / 256, 210 / 256, M_BODY)
            m.tri(cw, a, b, M_BODY, (sgnx, 0, 0))


def build_arm(m, skel, side):
    S = skel.at
    sgn = 1 if side == 'L' else -1
    clav, up, fore, hand = (S('bip01 %s %s' % (side, b)) for b in ('Clavicle', 'UpperArm', 'Forearm', 'Hand'))
    start = (-0.4, 4.4 * sgn, 61.8)
    d_end = norm(sub(hand, fore))
    end = add(hand, mul(d_end, 0.9))
    path = [start, up, fore, hand, end]
    keys = [(0.0, 3.0), (1.0, 2.9), (1.5, 2.65), (2.0, 2.45), (2.5, 2.75), (3.0, 3.35), (4.0, 3.7)]
    segs = 12
    P, UV, centers = [], [], []
    for r, (t, rad) in enumerate(keys):
        c, i, f = path_point(path, t)
        a, s, tt = ring_basis(sub(path[min(i + 1, 4)], path[i]))
        bones = ['bip01 %s Clavicle' % side, 'bip01 %s UpperArm' % side, 'bip01 %s Forearm' % side,
                 'bip01 %s Forearm' % side, 'bip01 %s Forearm' % side]
        if t <= 1.0:
            w = [(bones[0], 1 - t), (bones[1], t)]
        elif t <= 2.0:
            k = smooth(1.75, 2.0, t)
            w = [(bones[1], 1 - k), (bones[2], k)]
        else:
            w = [(bones[2], 1.0)]
        row, uvr = [], []
        for k in range(segs + 1):
            th = 2 * math.pi * k / segs
            if k < segs:
                droop = 1 + 0.25 * max(0.0, t - 2.4) * max(0.0, -math.sin(th))
                p = add(c, add(mul(s, rad * math.cos(th)), mul(tt, rad * droop * math.sin(th))))
                row.append(m.point(p, w))
            uvr.append(((192 + 62 * k / segs) / 256, (4 + 248 * r / (len(keys) - 1)) / 256))
        P.append(row)
        UV.append(uvr)
        centers.append(c)

    def out_fn(cen):
        best = min(range(len(centers)), key=lambda i: dot(sub(cen, centers[i]), sub(cen, centers[i])))
        return sub(cen, centers[best])
    m.grid(P, UV, M_ROBE, out_fn, closed=True)
    UVi = [[((128 + 62 * k / segs) / 256, (4 + 248 * r / (len(keys) - 1)) / 256) for k in range(segs + 1)]
           for r in range(len(keys))]
    m.grid(m.inset(P, out_fn), UVi, M_ROBE, lambda cen: mul(out_fn(cen), -1), closed=True)   # lining

    # Hand: a flattened tube from inside the sleeve to the fingertips.
    a, s, tt = ring_basis(d_end)
    tip = add(hand, mul(d_end, 7.4))
    keys = [(-1.4, 1.15, 0.85), (0.0, 1.3, 0.95), (1.5, 1.6, 1.0), (3.2, 1.7, 0.92),
            (4.6, 1.55, 0.7), (6.0, 1.3, 0.55), (7.0, 1.0, 0.45), (7.4, 0.55, 0.3)]
    P, UV, centers = [], [], []
    for r, (d, wid, thk) in enumerate(keys):
        c = add(hand, mul(d_end, d))
        w = [('bip01 %s Hand' % side, 1 - 0.5 * smooth(3.0, 6.0, d)),
             ('bip01 %s Finger1' % side, 0.5 * smooth(3.0, 6.0, d))]
        row, uvr = [], []
        for k in range(11):
            th = 2 * math.pi * k / 10
            if k < 10:
                p = add(c, add(mul(s, wid * math.cos(th)), mul(tt, thk * math.sin(th))))
                row.append(m.point(p, w))
            uvr.append(((8 + 112 * k / 10) / 256, (196 + 50 * r / (len(keys) - 1)) / 256))
        P.append(row)
        UV.append(uvr)
        centers.append(c)
    m.grid(P, UV, M_BODY, lambda cen: sub(cen, min(centers, key=lambda q: dot(sub(cen, q), sub(cen, q)))), closed=True)
    cen = tip
    ci = m.point(add(tip, mul(d_end, 0.15)), [('bip01 %s Finger1' % side, 0.5), ('bip01 %s Hand' % side, 0.5)])
    cw = m.wedge(ci, 64 / 256, 248 / 256, M_BODY)
    last = P[-1]
    for k in range(10):
        a1 = m.wedge(last[k], 60 / 256, 246 / 256, M_BODY)
        b1 = m.wedge(last[(k + 1) % 10], 68 / 256, 246 / 256, M_BODY)
        m.tri(cw, a1, b1, M_BODY, d_end)

    # Thumb, on the front side of the hand.
    base = add(add(hand, mul(d_end, 1.2)), mul(s, 1.0))
    tdir = norm(add(mul(d_end, 0.75), mul(s, 0.65)))
    ta, ts, tt2 = ring_basis(tdir)
    P, UV, cen = [], [], []
    for r, (d, rad) in enumerate(((0.0, 0.62), (1.4, 0.55), (2.6, 0.45), (3.2, 0.2))):
        c = add(base, mul(tdir, d))
        w = [('bip01 %s Hand' % side, 1 - smooth(0.5, 2.0, d)), ('bip01 %s Finger0' % side, smooth(0.5, 2.0, d))]
        row, uvr = [], []
        for k in range(9):
            th = 2 * math.pi * k / 8
            if k < 8:
                row.append(m.point(add(c, add(mul(ts, rad * math.cos(th)), mul(tt2, rad * math.sin(th)))), w))
            uvr.append(((10 + 40 * k / 8) / 256, (200 + 12 * r) / 256))
        P.append(row)
        UV.append(uvr)
        cen.append(c)
    m.grid(P, UV, M_BODY, lambda q: sub(q, min(cen, key=lambda c: dot(sub(q, c), sub(q, c)))), closed=True)


ROBE_KEYS = [  # z, cx, rx front, rx back, ry, half gap (deg)
    (66.0, -0.7, 2.8, 3.5, 3.8, 40),
    (63.2, -0.7, 4.0, 4.6, 8.0, 33),
    (58.5, -0.3, 5.6, 4.7, 7.6, 31),
    (55.0, -0.2, 6.0, 4.6, 7.3, 32),
    (52.0, -0.2, 5.8, 4.6, 7.0, 33),
    (45.0, -0.4, 5.8, 5.3, 7.3, 37),
    (36.0, -0.8, 7.0, 7.0, 9.0, 43),
    (24.0, -1.0, 8.3, 8.6, 10.4, 49),
    (12.0, -1.3, 9.3, 9.9, 11.4, 54),
    (6.5, -1.5, 9.7, 10.5, 11.9, 56)]

CHAINS = [  # continuous angle (deg, 0 = front, +Y side first), bones top->down
    (81, ['Cloak01 Ponytail1', 'Cloak01 Ponytail11', 'Cloak01 Ponytail12', 'Cloak01 Ponytail13', 'Cloak01 Ponytail14']),
    (132, ['Cloak02 Ponytail1', 'Cloak02 Ponytail11', 'Cloak02 Ponytail12', 'Cloak02 Ponytail13', 'Cloak02 Ponytail14']),
    (180, ['Cloak01 Tail', 'Cloak01 Tail1', 'Cloak01 Tail2', 'Cloak01 Tail3', 'Cloak01 Tail4']),
    (228, ['Cloak02 Ponytail2', 'Cloak02 Ponytail21', 'Cloak02 Ponytail22', 'Cloak02 Ponytail23', 'Cloak02 Ponytail24']),
    (279, ['Cloak01 Ponytail2', 'Cloak01 Ponytail21', 'Cloak01 Ponytail22', 'Cloak01 Ponytail23', 'Cloak01 Ponytail24'])]


def chain_weights(skel, bones, z):
    joints = [skel.at(b)[2] for b in bones]
    for k in range(len(bones)):
        lower = joints[k + 1] if k + 1 < len(joints) else -99
        if z > lower:
            # blend with the bone above near this joint
            if k > 0 and z > joints[k] - 1.5:
                t = smooth(joints[k] - 1.5, joints[k] + 1.5, z)
                return [(bones[k], 1 - t), (bones[k - 1], t)]
            return [(bones[k], 1.0)]
    return [(bones[-1], 1.0)]


def robe_weights(skel, z, a, y):
    upper = torso_weights(min(z, 64.5), y)
    if z >= 46.5:
        return upper
    if a <= CHAINS[0][0]:
        lw = chain_weights(skel, CHAINS[0][1], z)
    elif a >= CHAINS[-1][0]:
        lw = chain_weights(skel, CHAINS[-1][1], z)
    else:
        for (a0, b0), (a1, b1) in zip(CHAINS, CHAINS[1:]):
            if a0 <= a <= a1:
                t = (a - a0) / (a1 - a0)
                lw = [(b, w * (1 - t)) for b, w in chain_weights(skel, b0, z)] + \
                     [(b, w * t) for b, w in chain_weights(skel, b1, z)]
                break
    t = smooth(46.5, 42.5, z)
    return [(b, w * (1 - t)) for b, w in upper] + [(b, w * t) for b, w in lw]


def robe_u(a, gap):
    """Continuous angle a (gap..360-gap) -> u in 0..0.5; front panels get more room."""
    span = 360 - 2 * gap
    s = (a - gap) / span
    f = 40.0 / span
    if s < f:
        return 0.5 * 0.25 * s / f
    if s > 1 - f:
        return 0.5 * (0.75 + 0.25 * (s - (1 - f)) / f)
    return 0.5 * (0.25 + 0.5 * (s - f) / (1 - 2 * f))


def build_robe(m, skel):
    zs = []
    for a, b in zip(ROBE_KEYS, ROBE_KEYS[1:]):
        n = max(1, int(round((a[0] - b[0]) / 3.6)))
        zs += [lerp(a[0], b[0], i / n) for i in range(n)]
    zs.append(ROBE_KEYS[-1][0])
    cols = 30
    P, UV, UVi = [], [], []
    for z in zs:
        cx, rxf, rxb, ry, gap = keyframes(ROBE_KEYS, z)
        row, uvr, uvi = [], [], []
        for c in range(cols + 1):
            a = gap + (360 - 2 * gap) * c / cols
            th = math.radians(a)
            rx = rxf if math.cos(th) > 0 else rxb
            wave = 1 + 0.035 * smooth(44, 10, z) * math.sin(math.radians(a) * 9)
            x, y = cx + rx * wave * math.cos(th), ry * wave * math.sin(th)
            # front edges fall a bit forward and inward
            edge = max(0.0, 1 - min(c, cols - c) / 2.5)
            x += 0.35 * edge
            row.append(m.point((x, y, z), robe_weights(skel, z, a, y)))
            v = clamp((66.0 - z) / (66.0 - 6.5)) * 0.99
            uvr.append((robe_u(a, gap), v))
            uvi.append((0.5 + 0.25 * c / cols, v))
        P.append(row)
        UV.append(uvr)
        UVi.append(uvi)

    def out_fn(cen):
        cx = keyframes(ROBE_KEYS, cen[2])[0]
        return (cen[0] - cx, cen[1], 0.0)
    m.grid(P, UV, M_ROBE, out_fn)
    m.grid(m.inset(P, out_fn), UVi, M_ROBE, lambda c: mul(out_fn(c), -1))


# ---- hair -------------------------------------------------------------------

def cap_radius(theta, z, extra):
    rx, ry = head_radius(theta, max(z, HEAD_C[2] - 2.0))
    return rx + extra, ry + extra * 1.1


def hair_weights(z, front_side=0):
    if z >= 67:
        return [('bip01 Head', 1.0)]
    hw = 0.4 + 0.6 * smooth(50, 67, z)
    rest = 1 - hw
    if front_side:
        side = 'L' if front_side > 0 else 'R'
        return [('bip01 Head', hw), ('bip01 %s Clavicle' % side, rest * 0.6), ('bip01 Spine2', rest * 0.4)]
    return [('bip01 Head', hw), ('bip01 Neck', rest * 0.45), ('bip01 Spine2', rest * 0.55)]


def scalp(theta, z, extra):
    """Point on the head at height z, pushed outward by extra."""
    zc = min(z, HEAD_C[2] + HEAD_RZT - 0.05)
    rx, ry = head_radius(theta, zc)
    p = (HEAD_C[0] + rx * math.cos(theta), HEAD_C[1] + ry * math.sin(theta), zc)
    return add(p, mul(norm(sub(p, HEAD_C)), extra))


def cap_extra(theta):
    return 0.75 + 0.35 * (1 - math.cos(theta)) / 2


def hairline_phi(theta):
    """Polar angle (deg from top) where the scalp hair ends."""
    k = ((1 - math.cos(theta)) / 2) ** 0.75
    return 57 + (143 - 57) * k


def build_hair(m, skel):
    rnd = random.Random(1999)
    cx, cy, cz = HEAD_C

    # Scalp cap.
    segs, rows = 32, 9
    P, UV = [], []
    for r in range(rows + 1):
        row, uvr = [], []
        for c in range(segs + 1):
            th = -math.pi + 2 * math.pi * c / segs
            phi = math.radians(hairline_phi(th) * (0.02 + 0.98 * r / rows))
            z = cz + math.cos(phi) * (HEAD_RZT if phi < math.pi / 2 else HEAD_RZB)
            if c < segs:
                p = scalp(th, z, cap_extra(th))
                row.append(m.point(p, hair_weights(p[2])))
            uvr.append(((c / segs) * 0.98 + 0.01, 0.02 + 0.30 * r / rows))
        P.append(row)
        UV.append(uvr)
    m.grid(P, UV, M_HAIR, lambda c: sub(c, HEAD_C), closed=True, group=2)

    # Hanging strands: two layers around the sides and back.
    def drape(a_deg, z, off):
        th = math.radians(a_deg)
        off_top = off * smooth(78.5, 73.0, z)          # layers lie flat at the crown
        hp = scalp(th, max(z, cz - 2), cap_extra(th) + 0.1 + off_top)
        head = (hp[0], hp[1])
        if z > cz - 2:
            z = hp[2]
        rxb = lerp(5.6, 5.0, smooth(62, 48, z)) + off
        rxf = 5.0 + off
        ry = lerp(8.5, 7.3, smooth(62, 48, z)) + off
        rx = rxf if math.cos(th) > 0 else rxb
        low = (-1.3 + rx * math.cos(th), ry * math.sin(th))
        t = smooth(70.5, 62.5, z)
        return (lerp(head[0], low[0], t), lerp(head[1], low[1], t), z)

    def strand(a_c, half, z_top, z_end, off, ucol):
        rows = 14
        P, UV = [], []
        sway = rnd.uniform(-4, 4)
        for r in range(rows + 1):
            s = r / rows
            z = lerp(z_top, z_end, s)
            taper = 1 - 0.55 * s ** 1.6
            a = a_c + sway * s * s
            row, uvr = [], []
            for k, f in enumerate((-1.0, 0.0, 1.0)):
                bulge = 0.3 * (1 - abs(f)) * (1 - s * 0.5)
                p = drape(a + f * half * taper, z, off + bulge)
                if s > 0.85:   # tips curl very slightly outward
                    p = (p[0] + (p[0] + 1.3) * 0.02 * (s - 0.85) * 10, p[1] * (1 + 0.02 * (s - 0.85) * 10), p[2])
                row.append(m.point(p, hair_weights(z)))
                uvr.append((ucol + 0.11 * (f + 1) / 2, 0.30 + 0.69 * s))
            P.append(row)
            UV.append(uvr)
        m.grid(P, UV, M_HAIR, lambda c: None, group=2)

    def top_z(a):
        # Strands start near the crown and follow the scalp down.
        b = abs(((a + 180) % 360) - 180)
        return cz + lerp(5.6, 6.2, smooth(60, 150, b))

    def end_z(a):
        b = abs(((a + 180) % 360) - 180)          # 0 = front, 180 = back
        if b < 100:
            return lerp(63.5, 58.0, smooth(65, 100, b))
        return lerp(58.0, 48.5, smooth(100, 150, b))

    # One continuous sheet of hair around the sides and back: it reads as a
    # head of hair, the strand detail comes from the texture and from small
    # ripples in the surface. The tips are layered, not cut straight.
    a0, a1, cols, rows = 64.0, 296.0, 40, 16
    ripple = noise1(41, 6)
    ends = [end_z(lerp(a0, a1, c / cols)) + 1.1 * ripple(c * 0.9) for c in range(cols + 1)]
    for c in (0, 1, 2):            # soften the front edges
        ends[c] += (3 - c) * 1.2
        ends[cols - c] += (3 - c) * 1.2
    P, UV = [], []
    for r in range(rows + 1):
        s = r / rows
        row, uvr = [], []
        for c in range(cols + 1):
            a = lerp(a0, a1, c / cols)
            z = lerp(top_z(a), ends[c], s)
            wave = 0.18 * math.sin(c * 1.7) * smooth(0.25, 0.6, s)   # strand ripples
            p = drape(a, z, wave)
            if s > 0.88:   # tips turn slightly outward
                p = (p[0] + (p[0] + 1.3) * 0.015 * (s - 0.88) * 8, p[1] * (1 + 0.015 * (s - 0.88) * 8), p[2])
            row.append(m.point(p, hair_weights(p[2])))
            uvr.append((c / cols, 0.30 + 0.69 * s))
        P.append(row)
        UV.append(uvr)
    m.grid(P, UV, M_HAIR, lambda q: None, group=2)
    # A few looser locks on top for depth.
    for i in range(7):
        a = 92 + (360 - 184) * (i + rnd.uniform(0.3, 0.7)) / 7
        half = 9.0
        strand(a, half, top_z(a) - 1.5, end_z(a) + rnd.uniform(-1.5, 0.5), 0.32, rnd.uniform(0.0, 0.85))

    # Face-framing locks; the +Y one reaches the collarbone.
    for sgn, length in ((1, 1.0), (-1, 0.55)):
        th0 = math.radians(56 * sgn)
        p0 = scalp(th0, 77.0, cap_extra(th0) + 0.1)
        p1 = (5.6, 6.3 * sgn, 71.5)
        p2 = (4.9, 6.4 * sgn, 65.5)
        p3 = (lerp(5.0, 4.4, length), lerp(6.5, 5.1, length) * sgn, lerp(64.0, 56.5, length))
        rows = 11
        P, UV = [], []
        for r in range(rows + 1):
            s = r / rows
            c = bezier(p0, p1, p2, p3, s)
            dn = norm(sub(bezier(p0, p1, p2, p3, min(1, s + 0.02)), bezier(p0, p1, p2, p3, max(0, s - 0.02))))
            outward = norm((c[0] - 0.5, c[1], 0))
            side = norm(cross(dn, outward))
            wid = 1.25 * (1 - 0.6 * s ** 1.5)
            row, uvr = [], []
            for k, f in enumerate((-1.0, 0.0, 1.0)):
                p = add(add(c, mul(side, f * wid)), mul(outward, 0.25 * (1 - abs(f))))
                row.append(m.point(p, hair_weights(p[2], sgn)))
                uvr.append((0.86 + 0.12 * (f + 1) / 2, 0.30 + 0.69 * s))
            P.append(row)
            UV.append(uvr)
        m.grid(P, UV, M_HAIR, lambda c: None, group=2)

    # Side-swept fringe across the forehead (+Y direction), above the brows.
    for j, (a0, a1, zt, ze) in enumerate(((-8, 40, 79.6, 76.4), (-22, 24, 79.4, 76.9), (8, 52, 79.0, 75.7))):
        rows = 6
        P, UV = [], []
        d = (0.0, 1.0, 0.0)
        for r in range(rows + 1):
            s = r / rows
            a = math.radians(lerp(a0, a1, s))
            z = lerp(zt, ze, s * s)
            c = scalp(a, z, cap_extra(a) + 0.15 + 0.12 * j)
            a2 = math.radians(lerp(a0, a1, min(1, s + 0.05)))
            z2 = lerp(zt, ze, min(1, s + 0.05) ** 2)
            d = norm(sub(scalp(a2, z2, cap_extra(a2) + 0.15 + 0.12 * j), c)) if s < 0.95 else d
            nrm = norm(sub(c, HEAD_C))
            side = norm(cross(d, nrm))
            row, uvr = [], []
            for k, f in enumerate((-1.0, 0.0, 1.0)):
                p = add(add(c, mul(side, f * 1.1 * (1 - 0.6 * s))), mul(nrm, 0.15 * (1 - abs(f))))
                row.append(m.point(p, hair_weights(p[2])))
                uvr.append((0.2 + 0.3 * j + 0.1 * (f + 1) / 2, 0.30 + 0.4 * s))
            P.append(row)
            UV.append(uvr)
        m.grid(P, UV, M_HAIR, lambda c: None, group=2)

# ------------------------------------------------------------- painting ---


def paint_body(path):
    cv = Canvas(256, 256, SKIN)
    # Head region: everything above the hairline and the back is blond.
    for y in range(176):
        for x in range(256):
            u = x / 256
            a = (u * 256 - 128)
            th = a / 96 * 60 if abs(a) <= 96 else math.copysign(60 + (abs(a) - 96) / 31.5 * 120, a)
            z = HEAD_C[2] + HEAD_RZT - (y + 0.5) / 176 * (HEAD_RZT + HEAD_RZB)
            hl = HEAD_C[2] + math.cos(math.radians(hairline_phi(math.radians(th)))) * HEAD_RZT
            if z > hl - 0.6 or abs(th) > 75:
                cv.blend(x, y, BLOND, clamp((z - (hl - 1.4)) / 0.8) if abs(th) <= 75 else 1.0)
    # Soft shading on the face sides and under the chin.
    cv.shade(lambda x, y: 1.0 - 0.10 * clamp((abs(x - 128) - 40) / 50) if y < 176 else 1.0)
    cv.shade(lambda x, y: 1.0 - 0.10 * clamp((y - 150) / 25) if y < 176 else 1.0)

    def fpos(deg, z):
        u, v = head_uv(math.radians(deg), z)
        return u * 256, v * 256

    # Eyes (stylised, a bit large like the game's characters).
    for s in (1, -1):
        ex, ey = fpos(16.5 * s, 72.85)
        cv.ellipse(ex, ey, 13.0, 6.6, (250, 250, 248))
        cv.ellipse(ex - 0.8 * s, ey + 0.4, 6.0, 6.2, (58, 160, 98))
        cv.ellipse(ex - 0.8 * s, ey + 0.4, 4.0, 4.2, (30, 108, 64))
        cv.ellipse(ex - 0.8 * s, ey + 0.4, 2.3, 2.4, (12, 16, 14))
        cv.ellipse(ex - 2.4 * s, ey - 1.6, 1.4, 1.4, (255, 255, 255), 0.95)
        for i in range(-12, 13):                      # upper lid and lashes
            q = i / 12
            cv.ellipse(ex + q * 13.2, ey - 6.4 * math.sqrt(max(0, 1 - q * q)) - 0.3, 1.6, 1.4, (38, 28, 28), 0.95)
        cv.line(ex + 12.0 * s, ey - 2.0, ex + 16.0 * s, ey - 5.0, (38, 28, 28), 1.8)
        cv.line(ex + 8.0 * s, ey - 5.5, ex + 11.5 * s, ey - 8.5, (38, 28, 28), 1.2)
        for i in range(-10, 11):                      # lower lid
            q = i / 10
            cv.ellipse(ex + q * 12.0, ey + 6.2 * math.sqrt(max(0, 1 - q * q)), 0.9, 0.7, (186, 136, 126), 0.55)
        cv.ellipse(ex, ey - 9.5, 13, 3.0, (236, 196, 186), 0.25, 3)   # lid shadow
        bx, by = fpos(16.5 * s, 74.75)
        for i in range(-13, 14):                      # thin, arched brows
            q = i / 13
            cv.ellipse(bx + q * 14.0, by - 3.0 * (1 - q * q) + 1.4 * q * s, 1.5, 1.0, (200, 170, 122), 0.85)
        cx2, cy2 = fpos(31 * s, 70.3)
        cv.ellipse(cx2, cy2, 12, 7, (238, 160, 150), 0.25, 5)
    # Nose and lips.
    nx, ny = fpos(0, 71.0)
    cv.line(nx + 3.0, ny - 16, nx + 4.0, ny - 1, (214, 168, 150), 2.0, 0.35)
    cv.ellipse(nx - 2.6, ny + 1.5, 1.3, 0.8, (200, 146, 134), 0.35)
    cv.ellipse(nx + 2.6, ny + 1.5, 1.3, 0.8, (200, 146, 134), 0.35)
    cv.ellipse(nx, ny + 2.2, 5.0, 1.6, (232, 190, 176), 0.4, 2)
    mx, my = fpos(0, 69.45)
    cv.ellipse(mx, my - 1.0, 13.0, 2.0, (214, 128, 134), 0.9)
    cv.ellipse(mx, my + 1.6, 11.0, 2.4, (226, 146, 150), 0.9)
    cv.line(mx - 13, my + 0.1, mx + 13, my + 0.1, (150, 74, 84), 1.1, 0.8)
    cv.line(mx + 12, my + 0.1, mx + 15, my - 1.4, (165, 100, 104), 0.9, 0.6)   # a small smirk
    cv.ellipse(mx + 3.0, my + 2.2, 3.5, 0.9, (248, 206, 210), 0.5)

    # Tights and shoes.
    tn = noise1(5)
    for y in range(176, 256):
        for x in range(128, 192):
            f = 0.9 + 0.25 * math.exp(-((x - 160) / 10) ** 2) + 0.04 * tn(y / 7)
            cv.px[y][x] = [c * f for c in TIGHTS]
        for x in range(192, 256):
            f = 1.0 + 1.8 * math.exp(-((x - 222) / 4) ** 2) * (1 if y > 186 else 0)
            cv.px[y][x] = [c * f for c in SHOE]
    # Hands: knuckle lines.
    for i in range(4):
        cv.line(70 + i * 9, 236, 72 + i * 9, 250, (220, 180, 165), 1.0, 0.5)
    cv.save(path)


def read_bmp(path):
    b = open(path, 'rb').read()
    off, = struct.unpack_from('<I', b, 10)
    w, h, _, bpp, comp = struct.unpack_from('<iiHHI', b, 18)
    if bpp not in (24, 32) or comp not in (0, 3):
        raise SystemExit('%s: unsupported BMP' % path)
    step, row = bpp // 8, ((w * bpp // 8) + 3) & ~3
    flip, h = h > 0, abs(h)
    cv = Canvas(w, h, (0, 0, 0))
    for y in range(h):
        base = off + (h - 1 - y if flip else y) * row
        for x in range(w):
            p = base + x * step
            cv.px[y][x] = [b[p + 2], b[p + 1], b[p]]
    return cv


def paint_face(src, path):
    """Draco's face texture, made feminine. Positions are for his 256x256
    skDracoTex2 (left eye ~157,120; mouth ~179,157)."""
    import colorsys
    cv = read_bmp(src)
    if cv.w != 256 or cv.h != 256:
        raise SystemExit('unexpected skDracoTex2 size')
    # Hair: golden -> platinum.
    for y in range(256):
        for x in range(256):
            r, g, b = cv.px[y][x]
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            if 0.07 < h < 0.16 and s > 0.42 and not (130 < x < 230 and 95 < y < 190):
                cv.px[y][x] = [c * (0.55 + 0.5 * v) for c in BLOND]
    # Lighter, smoother skin on the face.
    for y in range(95, 190):
        for x in range(128, 230):
            r, g, b = cv.px[y][x]
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            if h < 0.1 and s < 0.45:
                cv.px[y][x] = [min(255, r * 1.03 + 4), min(255, g * 1.03 + 6), min(255, b * 1.03 + 8)]
    # Remove the heavy brows: copy the forehead skin downward.
    for x in range(136, 218):
        top = cv.px[97][x]
        for y in range(99, 114):
            k = 1 - abs(y - 106.5) / 9
            cv.blend(x, y, top, 0.9 * clamp(k * 1.6))
    # Thin, arched brows, a bit higher.
    for cx_, s in ((157.0, -1), (198.5, 1)):
        for i in range(-14, 15):
            q = i / 14
            x = cx_ + q * 15
            y = 104.5 - 3.2 * (1 - q * q) + 0.9 * q * s
            th = 1.3 * (1 - 0.6 * abs(q + 0.35 * s))
            cv.ellipse(x, y, 1.2, max(0.5, th), (176, 140, 98), 0.85)
    # Eyes: green iris, dark lashes with a small flick.
    for ex, s in ((157.5, -1), (198.75, 1)):
        for y in range(112, 129):
            for x in range(int(ex - 12), int(ex + 13)):
                r, g, b = cv.px[y][x]
                if b > r + 6 and b > 60:
                    l = (r + g + b) / 3 / 255
                    cv.px[y][x] = [40 * l * 1.6, 150 * l * 1.6, 90 * l * 1.6]
        for i in range(-12, 13):
            q = i / 12
            cv.ellipse(ex + q * 11.5, 120 - 4.6 * math.sqrt(max(0, 1 - q * q)) - 0.6, 1.1, 0.9, (36, 26, 26), 0.95)
        cv.line(ex + 11.0 * s, 119.2, ex + 13.6 * s, 117.4, (36, 26, 26), 1.2, 0.9)
        cv.ellipse(ex, 113, 12, 2.4, (214, 170, 168), 0.25, 2)     # soft lid colour
    # Fuller, pink lips.
    for y in range(148, 167):
        for x in range(156, 202):
            d = ((x - 178.75) / 19) ** 2 + ((y - 157) / 7.5) ** 2
            if d < 1:
                r, g, b = cv.px[y][x]
                if r > g + 25:
                    cv.blend(x, y, (214, 108, 124), 0.55 * (1 - d) + 0.15)
    cv.ellipse(178.75, 159.5, 9, 2.0, (246, 190, 196), 0.35, 2)
    # Blush.
    for cx_ in (150, 208):
        cv.ellipse(cx_, 140, 11, 7, (240, 150, 150), 0.20, 5)
    cv.save(path)


def paint_robe(path):
    cv = Canvas(256, 256, ROBE)
    folds = noise1(11, 5)
    grain = noise1(12, 8)
    for y in range(256):
        for x in range(256):
            if x < 128:
                u = x / 128
                f = 1.0 + 0.55 * max(0.0, folds(u * 9 + y / 256 * 0.7)) * (0.4 + 0.6 * y / 256) + 0.06 * grain(x * 0.7 + y * 0.05)
                cv.px[y][x] = [c * f for c in ROBE]
            elif x < 192:
                u = (x - 128) / 64
                f = 0.75 + 0.35 * max(0.0, folds(u * 7 + 3)) + 0.06 * grain(y * 0.3)
                cv.px[y][x] = [c * f for c in LINING]
            else:
                f = 1.0 + 0.4 * max(0.0, folds((x - 192) / 64 * 5 + 1.5)) + 0.05 * grain(y * 0.4)
                cv.px[y][x] = [c * f for c in ROBE]
    # Green trim along the front edges and the hem, sleeve cuffs.
    cv.rect(0, 0, 4, 256, GREEN)
    cv.rect(124, 0, 128, 256, GREEN)
    cv.rect(0, 246, 128, 256, GREEN)
    cv.rect(192, 228, 256, 240, GREEN)
    cv.rect(192, 240, 256, 256, LINING)
    # Crest on the left chest (+Y side, front panel).
    gap = keyframes(ROBE_KEYS, 56.0)[4]
    u = robe_u(gap + 15, gap) * 256
    v = (66 - 56) / (66 - 6.5) * 256
    cv.ellipse(u, v, 7.5, 9.5, SILVER)
    cv.ellipse(u, v + 0.5, 6.3, 8.3, (24, 104, 58))
    for i in range(14):
        t = i / 13
        cv.ellipse(u + 3.0 * math.sin(t * 2 * math.pi * 1.2), v - 6 + 12 * t, 1.0, 1.0, SILVER, 0.9)
    cv.save(path)


def paint_hair(path):
    cv = Canvas(128, 256, BLOND)
    streak = noise1(21, 10)
    fine = noise1(22, 12)
    for y in range(256):
        v = y / 256
        for x in range(128):
            u = x / 128
            f = 1.0 + 0.12 * streak(u * 18 + v * 0.8) + 0.07 * fine(u * 90)
            f -= 0.10 * max(0.0, math.sin(u * 2 * math.pi * 9 + 0.6 * streak(v * 3))) ** 6   # lock edges
            f *= 0.86 + 0.14 * smooth(0.0, 0.25, v)            # darker roots
            f *= 1.0 + 0.05 * math.exp(-((v - 0.42) / 0.12) ** 2)   # soft shine
            f *= 1.0 + 0.05 * smooth(0.7, 1.0, v)               # light tips
            cv.px[y][x] = [c * f for c in BLOND]
    cv.save(path)


def paint_uniform(path):
    """Vest, shirt, tie and skirt with shading: knit ribs, darker sides,
    shadow under the bust, folds at the waist, pleats on the skirt."""
    cv = Canvas(256, 256, VEST)
    knit = noise1(31, 6)
    fold = noise1(32, 5)

    def th_of(x):
        return (x / 256 - 0.5) * 360

    def z_of(y):
        return 66 - y / 160 * 28

    for y in range(160):
        z = z_of(y)
        vhalf = 36 * smooth(53.0, 64.5, z)
        for x in range(256):
            th = th_of(x)
            tr = math.radians(th)
            front = max(0.0, math.cos(tr))
            # light from the front-top: sides and back darker
            light = 0.70 + 0.30 * front + 0.08 * smooth(50, 62, z)
            bust = sum(math.exp(-((th - b) / 14) ** 2) for b in (24, -24))
            light += 0.12 * bust * math.exp(-((z - 57) / 2.2) ** 2)      # bust highlight
            light -= 0.22 * bust * math.exp(-((z - 52.6) / 1.2) ** 2)    # shadow underneath
            light -= 0.10 * max(0.0, fold(th * 0.09 + z * 0.15)) * smooth(51, 44, z)   # waist folds
            rib = 0.07 * (1 if (x // 2) % 2 else -1) + 0.03 * knit(y * 1.7)
            col = [c * (light + rib) for c in VEST]
            if 41.2 < z < 43.0:
                col = [c * light for c in (GREEN if z > 42.1 else SILVER)]
            if abs(th) < vhalf and z > 53:
                # shirt: shaded towards the V edges and under the collar
                edge = 1 - abs(th) / max(vhalf, 1)
                sh = 0.78 + 0.22 * smooth(0.0, 0.5, edge) - 0.12 * smooth(62.5, 64.5, z) * (1 - edge)
                sh -= 0.06 * max(0.0, fold(th * 0.4 + z * 0.6))
                col = [236 * sh, 236 * sh, 234 * sh]
                if abs(th) < 6.5 and z < 64.2:                   # tie with stripes
                    band = int(z * 1.6 + th * 0.12) % 3
                    base = GREEN if band else SILVER
                    tsh = 0.85 + 0.2 * (1 - abs(th) / 6.5) - 0.1 * smooth(56, 53, z)
                    col = [c * tsh for c in base]
                if 64.2 <= z and abs(th) < 7.5:
                    col = [c * (0.8 + 0.25 * (1 - abs(th) / 7.5)) for c in GREEN]   # knot
            elif abs(abs(th) - vhalf) < 2.2 and z > 53:
                col = [c * light for c in (GREEN if abs(th) > vhalf else SILVER)]
            if z > 64.0 and 7 < abs(th) < 27:                    # collar points
                col = [244 * light, 244 * light, 242 * light]
            cv.px[y][x] = col
    for y in range(160, 256):
        z = 46.5 - (y - 160) / 95 * 18
        for x in range(256):
            th = math.radians(th_of(x))
            light = 0.72 + 0.28 * max(0.0, math.cos(th))
            f = light * (1.0 + 0.22 * math.cos(16 * th) - 0.14 * smooth(30.5, 28.5, z)
                         - 0.10 * smooth(43, 46.5, z))
            cv.px[y][x] = [c * f for c in SKIRT]
    cv.save(path)


def main():
    if len(sys.argv) not in (3, 5):
        raise SystemExit(__doc__)
    if len(sys.argv) == 5:
        use_draco_head_shape()
        m = build(Skeleton(sys.argv[1]), sys.argv[2], (sys.argv[3], sys.argv[4]))
    else:
        m = build(Skeleton(sys.argv[1]), sys.argv[2])
    print('Draconia (custom): %d points, %d faces' % (len(m.points), len(m.faces)))


if __name__ == '__main__':
    main()
