package main

// Draconia Malfoy: generates the model (PSK) and its textures (BMP).
// Body, hair, uniform, robe and all textures are generated here. Only
// Harry's skeleton (so his animations work) and Draco's head (made
// feminine) are read from the player's own game files. Nothing from the
// game is stored in the repository.
//
// Coordinates (Unreal): X forward (face), Y left, Z up, feet at Z=0.

import (
	"encoding/binary"
	"errors"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

type v3 [3]float64

func vadd(a, b v3) v3         { return v3{a[0] + b[0], a[1] + b[1], a[2] + b[2]} }
func vsub(a, b v3) v3         { return v3{a[0] - b[0], a[1] - b[1], a[2] - b[2]} }
func vmul(a v3, s float64) v3 { return v3{a[0] * s, a[1] * s, a[2] * s} }
func vdot(a, b v3) float64    { return a[0]*b[0] + a[1]*b[1] + a[2]*b[2] }
func vcross(a, b v3) v3 {
	return v3{a[1]*b[2] - a[2]*b[1], a[2]*b[0] - a[0]*b[2], a[0]*b[1] - a[1]*b[0]}
}
func vnorm(a v3) v3 {
	l := math.Sqrt(vdot(a, a))
	if l == 0 {
		l = 1
	}
	return v3{a[0] / l, a[1] / l, a[2] / l}
}
func lerp(a, b, t float64) float64 { return a + (b-a)*t }
func lerp3(a, b v3, t float64) v3 {
	return v3{lerp(a[0], b[0], t), lerp(a[1], b[1], t), lerp(a[2], b[2], t)}
}
func clampf(x, a, b float64) float64 {
	if x < a {
		return a
	}
	if x > b {
		return b
	}
	return x
}
func clamp01(x float64) float64 { return clampf(x, 0, 1) }
func smooth(e0, e1, x float64) float64 {
	t := clamp01((x - e0) / (e1 - e0))
	return t * t * (3 - 2*t)
}
func sq(x float64) float64  { return x * x }
func rad(d float64) float64 { return d * math.Pi / 180 }
func deg(r float64) float64 { return r * 180 / math.Pi }
func pymod(a, b float64) float64 {
	m := math.Mod(a, b)
	if m != 0 && (m < 0) != (b < 0) {
		m += b
	}
	return m
}

// keyframes: rows sorted by z (first value) descending; linear interpolation.
func keyframes(keys [][]float64, z float64) []float64 {
	if z >= keys[0][0] {
		return keys[0][1:]
	}
	for i := 0; i+1 < len(keys); i++ {
		a, b := keys[i], keys[i+1]
		if a[0] >= z && z >= b[0] {
			t := (a[0] - z) / (a[0] - b[0])
			out := make([]float64, len(a)-1)
			for k := range out {
				out[k] = lerp(a[k+1], b[k+1], t)
			}
			return out
		}
	}
	return keys[len(keys)-1][1:]
}

func bezier(p0, p1, p2, p3 v3, t float64) v3 {
	u := 1 - t
	return vadd(vadd(vmul(p0, u*u*u), vmul(p1, 3*u*u*t)), vadd(vmul(p2, 3*u*t*t), vmul(p3, t*t*t)))
}

// ---------------------------------------------------------------- PSK ---

type pskChunk struct {
	off, size, count int
	flags            int32
}

func readChunks(data []byte) map[string]pskChunk {
	ch := map[string]pskChunk{}
	o := 0
	for o+32 <= len(data) {
		name := string(data[o : o+20])
		if i := strings.IndexByte(name, 0); i >= 0 {
			name = name[:i]
		}
		flags := int32(binary.LittleEndian.Uint32(data[o+20:]))
		size := int(int32(binary.LittleEndian.Uint32(data[o+24:])))
		count := int(int32(binary.LittleEndian.Uint32(data[o+28:])))
		if size < 0 || count < 0 || o+32+size*count > len(data) {
			break
		}
		ch[name] = pskChunk{o + 32, size, count, flags}
		o += 32 + size*count
	}
	return ch
}

func f32(b []byte, o int) float64 {
	return float64(math.Float32frombits(binary.LittleEndian.Uint32(b[o:])))
}

type quat [4]float64

func qmul(a, b quat) quat {
	ax, ay, az, aw := a[0], a[1], a[2], a[3]
	bx, by, bz, bw := b[0], b[1], b[2], b[3]
	return quat{aw*bx + ax*bw + ay*bz - az*by,
		aw*by - ax*bz + ay*bw + az*bx,
		aw*bz + ax*by - ay*bx + az*bw,
		aw*bw - ax*bx - ay*by - az*bz}
}

func qrot(q quat, v v3) v3 {
	t := qmul(qmul(q, quat{v[0], v[1], v[2], 0}), quat{-q[0], -q[1], -q[2], q[3]})
	return v3{t[0], t[1], t[2]}
}

type skeleton struct {
	data  []byte
	ch    map[string]pskChunk
	names []string
	pos   []v3
	rot   []quat // world rotation of each bone (bone space -> model space)
	index map[string]int
}

func loadSkeleton(path string) (*skeleton, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	return parseSkeleton(data, path)
}

func parseSkeleton(data []byte, path string) (*skeleton, error) {
	s := &skeleton{data: data, ch: readChunks(data), index: map[string]int{}}
	c, ok := s.ch["REFSKELT"]
	if !ok || c.size < 120 {
		return nil, fmt.Errorf("%s: no skeleton", filepath.Base(path))
	}
	type wq struct {
		q quat
		p v3
	}
	var world []wq
	for i := 0; i < c.count; i++ {
		p := c.off + i*c.size
		name := string(data[p : p+64])
		if k := strings.IndexByte(name, 0); k >= 0 {
			name = name[:k]
		}
		parent := int(int32(binary.LittleEndian.Uint32(data[p+72:])))
		q := quat{f32(data, p+76), f32(data, p+80), f32(data, p+84), f32(data, p+88)}
		pos := v3{f32(data, p+92), f32(data, p+96), f32(data, p+100)}
		if i == 0 {
			world = append(world, wq{q, pos})
		} else {
			if parent < 0 || parent >= len(world) {
				return nil, errors.New("bad skeleton")
			}
			pw := world[parent]
			qc := quat{-q[0], -q[1], -q[2], q[3]}
			world = append(world, wq{qmul(pw.q, qc), vadd(pw.p, qrot(pw.q, pos))})
		}
		s.names = append(s.names, name)
	}
	for i, w := range world {
		s.pos = append(s.pos, w.p)
		s.rot = append(s.rot, w.q)
		s.index[strings.ToLower(s.names[i])] = i
	}
	return s, nil
}

type boneMissing string

func (s *skeleton) bone(name string) int {
	i, ok := s.index[strings.ToLower(name)]
	if !ok {
		panic(boneMissing(name))
	}
	return i
}

func (s *skeleton) at(name string) v3 { return s.pos[s.bone(name)] }

// ---------------------------------------------------------------- mesh ---

type bw struct {
	bone string // name, or "" when idx is set
	idx  int
	w    float64
}

func B(name string, w float64) bw { return bw{bone: name, w: w} }

type wedge struct {
	p    int
	u, v float64
	mat  int
}

type face struct {
	a, b, c, mat, group int
}

type boneW struct {
	idx int
	w   float64
}

type mesh struct {
	skel    *skeleton
	points  []v3
	weights [][]boneW
	wedges  []wedge
	faces   []face
}

func (m *mesh) point(p v3, ws []bw) int {
	tot := 0.0
	for _, x := range ws {
		tot += x.w
	}
	if tot == 0 {
		tot = 1
	}
	merged := map[int]float64{}
	var order []int
	for _, x := range ws {
		if x.w > 0.001 {
			i := x.idx
			if x.bone != "" {
				i = m.skel.bone(x.bone)
			}
			if _, ok := merged[i]; !ok {
				order = append(order, i)
			}
			merged[i] += x.w / tot
		}
	}
	sort.Ints(order)
	out := make([]boneW, 0, len(order))
	for _, i := range order {
		out = append(out, boneW{i, merged[i]})
	}
	m.points = append(m.points, p)
	m.weights = append(m.weights, out)
	return len(m.points) - 1
}

func (m *mesh) weightsOf(pi int) []bw {
	var out []bw
	for _, x := range m.weights[pi] {
		out = append(out, bw{idx: x.idx, w: x.w})
	}
	return out
}

func (m *mesh) wedge(pi int, u, v float64, mat int) int {
	m.wedges = append(m.wedges, wedge{pi, u, v, mat})
	return len(m.wedges) - 1
}

// tri: outward is the direction the visible side faces; nil = both sides.
func (m *mesh) tri(w0, w1, w2, mat int, outward *v3, group int) {
	p0, p1, p2 := m.points[m.wedges[w0].p], m.points[m.wedges[w1].p], m.points[m.wedges[w2].p]
	n := vcross(vsub(p1, p0), vsub(p2, p0))
	if vdot(n, n) < 1e-10 {
		return
	}
	if outward == nil {
		m.faces = append(m.faces, face{w0, w1, w2, mat, group}, face{w0, w2, w1, mat, group})
		return
	}
	// Unreal: the visible side is clockwise, i.e. n . outward < 0 here.
	if vdot(n, *outward) > 0 {
		w1, w2 = w2, w1
	}
	m.faces = append(m.faces, face{w0, w1, w2, mat, group})
}

type uv struct{ u, v float64 }
type outFn func(v3) *v3

func out(v v3) *v3 { return &v }

// grid: P rows of point indices; UV rows of (u, v), one more column than P
// when closed (seam).
// hairOut points away from the head: from its centre above the ears, and
// horizontally away from the neck axis below (hanging hair).
func hairOut(c v3) *v3 {
	o := vsub(c, headC)
	if c[2] < headC[2] {
		o = v3{c[0] + 1.3, c[1], 0}
	}
	return &o
}

// hairSheet: hair seen from both sides. Instead of two opposite faces on the
// same vertices (their normals cancel out and the lighting breaks), the
// outside and a slightly inset inside layer each get their own vertices.
func (m *mesh) hairSheet(P [][]int, UV [][]uv, mat int, group int) {
	m.grid(P, UV, mat, hairOut, false, group)
	Q := m.inset(P, hairOut)
	m.grid(Q, UV, mat, func(c v3) *v3 { o := vmul(*hairOut(c), -1); return &o }, false, group)
}

func (m *mesh) grid(P [][]int, UV [][]uv, mat int, fn outFn, closed bool, group int) {
	rows, cols := len(P), len(P[0])
	W := make([][]int, rows)
	for r := 0; r < rows; r++ {
		for c := range UV[r] {
			W[r] = append(W[r], m.wedge(P[r][c%cols], UV[r][c].u, UV[r][c].v, mat))
		}
	}
	ccount := cols - 1
	if closed {
		ccount = cols
	}
	for r := 0; r < rows-1; r++ {
		for c := 0; c < ccount; c++ {
			a, b := W[r][c], W[r][c+1]
			d, e := W[r+1][c], W[r+1][c+1]
			var cen v3
			for _, x := range []int{a, b, d, e} {
				cen = vadd(cen, m.points[m.wedges[x].p])
			}
			cen = vmul(cen, 0.25)
			o := fn(cen)
			m.tri(a, b, e, mat, o, group)
			m.tri(a, e, d, mat, o, group)
		}
	}
}

// inset: copy of the grid P moved inward by d (linings).
func (m *mesh) inset(P [][]int, fn outFn) [][]int {
	const d = 0.12
	Q := make([][]int, len(P))
	for r, row := range P {
		for _, pi := range row {
			p := m.points[pi]
			o := fn(p)
			p2 := p
			if o != nil && vdot(*o, *o) > 1e-8 {
				p2 = vsub(p, vmul(vnorm(*o), d))
			}
			m.points = append(m.points, p2)
			m.weights = append(m.weights, append([]boneW(nil), m.weights[pi]...))
			Q[r] = append(Q[r], len(m.points)-1)
		}
	}
	return Q
}

func (m *mesh) write(path string, mats []string) error {
	ref := m.skel.ch["REFSKELT"]
	var buf []byte
	le := binary.LittleEndian
	chunk := func(name string, size, count int, payload []byte) {
		flags := int32(1999801)
		if c, ok := m.skel.ch[name]; ok {
			flags = c.flags
		}
		n := make([]byte, 20)
		copy(n, name)
		buf = append(buf, n...)
		buf = le.AppendUint32(buf, uint32(flags))
		buf = le.AppendUint32(buf, uint32(size))
		buf = le.AppendUint32(buf, uint32(count))
		buf = append(buf, payload...)
	}
	if len(m.wedges) > 65535 || len(m.points) > 65535 {
		return errors.New("model too large")
	}
	chunk("ACTRHEAD", 0, 0, nil)
	var p []byte
	for _, x := range m.points {
		for k := 0; k < 3; k++ {
			p = le.AppendUint32(p, math.Float32bits(float32(x[k])))
		}
	}
	chunk("PNTS0000", 12, len(m.points), p)
	p = nil
	for _, w := range m.wedges {
		p = le.AppendUint16(p, uint16(w.p))
		p = le.AppendUint16(p, 0)
		p = le.AppendUint32(p, math.Float32bits(float32(w.u)))
		p = le.AppendUint32(p, math.Float32bits(float32(w.v)))
		p = append(p, byte(w.mat), 0)
		p = le.AppendUint16(p, 0)
	}
	chunk("VTXW0000", 16, len(m.wedges), p)
	p = nil
	for _, f := range m.faces {
		p = le.AppendUint16(p, uint16(f.a))
		p = le.AppendUint16(p, uint16(f.b))
		p = le.AppendUint16(p, uint16(f.c))
		p = append(p, byte(f.mat), 0)
		p = le.AppendUint32(p, uint32(int32(f.group)))
	}
	chunk("FACE0000", 12, len(m.faces), p)
	p = nil
	for i, name := range mats {
		n := make([]byte, 64)
		copy(n, name)
		p = append(p, n...)
		for _, v := range []int32{int32(i), 0, 0, 0, 1, 0} {
			p = le.AppendUint32(p, uint32(v))
		}
	}
	chunk("MATT0000", 88, len(mats), p)
	chunk("REFSKELT", ref.size, ref.count, m.skel.data[ref.off:ref.off+ref.size*ref.count])
	p = nil
	n := 0
	for pi, ws := range m.weights {
		for _, x := range ws {
			p = le.AppendUint32(p, math.Float32bits(float32(x.w)))
			p = le.AppendUint32(p, uint32(int32(pi)))
			p = le.AppendUint32(p, uint32(int32(x.idx)))
			n++
		}
	}
	chunk("RAWWEIGHTS", 12, n, p)
	return os.WriteFile(path, buf, 0o644)
}

// ------------------------------------------------------------- texture ---

type rgb [3]float64

type canvas struct {
	w, h int
	px   [][]rgb
}

func newCanvas(w, h int, c rgb) *canvas {
	cv := &canvas{w: w, h: h, px: make([][]rgb, h)}
	for y := range cv.px {
		cv.px[y] = make([]rgb, w)
		for x := range cv.px[y] {
			cv.px[y][x] = c
		}
	}
	return cv
}

func (cv *canvas) blend(x, y int, c rgb, a float64) {
	if x >= 0 && x < cv.w && y >= 0 && y < cv.h && a > 0 {
		a = math.Min(1, a)
		p := &cv.px[y][x]
		for k := 0; k < 3; k++ {
			p[k] = p[k]*(1-a) + c[k]*a
		}
	}
}

func (cv *canvas) rect(x0, y0, x1, y1 float64, c rgb) {
	for y := max(0, int(y0)); y < min(cv.h, int(math.Ceil(y1))); y++ {
		for x := max(0, int(x0)); x < min(cv.w, int(math.Ceil(x1))); x++ {
			cv.blend(x, y, c, 1)
		}
	}
}

func (cv *canvas) ellipse(cx, cy, rx, ry float64, c rgb, a, soft float64) {
	m := math.Max(rx, ry)
	for y := int(cy - ry - 2); y < int(cy+ry+3); y++ {
		for x := int(cx - rx - 2); x < int(cx+rx+3); x++ {
			d := math.Sqrt(sq((float64(x)+.5-cx)/rx) + sq((float64(y)+.5-cy)/ry))
			if d < 1+soft/m {
				edge := clamp01((1-d)*m/soft + 0.5)
				cv.blend(x, y, c, a*edge)
			}
		}
	}
}

func (cv *canvas) line(x0, y0, x1, y1 float64, c rgb, width, a float64) {
	n := int(math.Max(math.Abs(x1-x0), math.Abs(y1-y0))*2) + 1
	for i := 0; i <= n; i++ {
		t := float64(i) / float64(n)
		cv.ellipse(lerp(x0, x1, t), lerp(y0, y1, t), width/2, width/2, c, a/2, 0.8)
	}
}

func (cv *canvas) shade(fn func(x, y int) float64) {
	for y := 0; y < cv.h; y++ {
		for x := 0; x < cv.w; x++ {
			if f := fn(x, y); f != 1.0 {
				p := &cv.px[y][x]
				for k := 0; k < 3; k++ {
					p[k] *= f
				}
			}
		}
	}
}

func scale(c rgb, f float64) rgb { return rgb{c[0] * f, c[1] * f, c[2] * f} }

func (cv *canvas) save(path string) error {
	row := (cv.w*3 + 3) &^ 3
	le := binary.LittleEndian
	b := []byte("BM")
	b = le.AppendUint32(b, uint32(54+row*cv.h))
	b = le.AppendUint32(b, 0)
	b = le.AppendUint32(b, 54)
	for _, v := range []uint32{40, uint32(cv.w), uint32(cv.h)} {
		b = le.AppendUint32(b, v)
	}
	b = le.AppendUint16(b, 1)
	b = le.AppendUint16(b, 24)
	for _, v := range []uint32{0, uint32(row * cv.h), 2835, 2835, 0, 0} {
		b = le.AppendUint32(b, v)
	}
	for y := cv.h - 1; y >= 0; y-- {
		for _, p := range cv.px[y] {
			b = append(b, byte(int(clampf(p[2], 0, 255))), byte(int(clampf(p[1], 0, 255))), byte(int(clampf(p[0], 0, 255))))
		}
		for k := cv.w * 3; k < row; k++ {
			b = append(b, 0)
		}
	}
	return os.WriteFile(path, b, 0o644)
}

func readBMP(path string) (*canvas, error) {
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	if len(b) < 54 {
		return nil, errors.New("bad BMP")
	}
	le := binary.LittleEndian
	off := int(le.Uint32(b[10:]))
	w := int(int32(le.Uint32(b[18:])))
	h := int(int32(le.Uint32(b[22:])))
	bpp := int(le.Uint16(b[28:]))
	comp := le.Uint32(b[30:])
	if (bpp != 24 && bpp != 32) || (comp != 0 && comp != 3) || w <= 0 || w > 4096 || h == 0 || h > 4096 || h < -4096 {
		return nil, fmt.Errorf("%s: unsupported BMP", filepath.Base(path))
	}
	step, row := bpp/8, ((w*bpp/8)+3)&^3
	flip := h > 0
	if h < 0 {
		h = -h
	}
	if off+row*h > len(b) {
		return nil, errors.New("truncated BMP")
	}
	cv := newCanvas(w, h, rgb{})
	for y := 0; y < h; y++ {
		base := off + y*row
		if flip {
			base = off + (h-1-y)*row
		}
		for x := 0; x < w; x++ {
			p := base + x*step
			cv.px[y][x] = rgb{float64(b[p+2]), float64(b[p+1]), float64(b[p])}
		}
	}
	return cv, nil
}

func noise1(seed uint32, n int) func(float64) float64 {
	r := newPyRandom(seed)
	type wave struct{ f, p, a float64 }
	var ws []wave
	tot := 0.0
	for i := 0; i < n; i++ {
		f := r.Uniform(1, 9) * float64(i+1)
		p := r.Uniform(0, 6.3)
		a := 1.0 / float64(i+1)
		ws = append(ws, wave{f, p, a})
		tot += a
	}
	return func(x float64) float64 {
		s := 0.0
		for _, w := range ws {
			s += w.a * math.Sin(w.f*x+w.p)
		}
		return s / tot
	}
}

// Python's colorsys.rgb_to_hsv.
func rgbToHSV(r, g, b float64) (h, s, v float64) {
	maxc := math.Max(r, math.Max(g, b))
	minc := math.Min(r, math.Min(g, b))
	v = maxc
	if minc == maxc {
		return 0, 0, v
	}
	rng := maxc - minc
	s = rng / maxc
	rc, gc, bc := (maxc-r)/rng, (maxc-g)/rng, (maxc-b)/rng
	switch {
	case r == maxc:
		h = bc - gc
	case g == maxc:
		h = 2 + rc - bc
	default:
		h = 4 + gc - rc
	}
	return pymod(h/6, 1), s, v
}

// ---------------------------------------------------------- the model ---

var (
	cSkin   = rgb{246, 220, 203}
	cBlond  = rgb{240, 230, 198}
	cRobe   = rgb{24, 25, 30}
	cLining = rgb{16, 92, 52}
	cGreen  = rgb{22, 118, 64}
	cSilver = rgb{196, 200, 206}
	cVest   = rgb{126, 129, 134}
	cSkirt  = rgb{84, 86, 93}
	cTights = rgb{42, 42, 48}
	cShoe   = rgb{16, 16, 18}
)

const (
	mBody = iota
	mRobe
	mHair
	mUniform
	mFace
	mHand // Hermione's hand texture (her skin texture, from the player's game)
)

// Head shape (scalp ellipsoid that encloses Draco's scaled head).
var headC = v3{0.8, 0, 73.6}

const (
	headRXF, headRXB, headRY, headRZT, headRZB = 6.3, 6.6, 5.45, 7.3, 6.9
	dracoScale                                 = 0.88
)

func headRadius(theta, z float64) (float64, float64) {
	dz := z - headC[2]
	var k, jaw float64
	if dz >= 0 {
		k = math.Sqrt(math.Max(0, 1-sq(dz/headRZT)))
		jaw = 1
	} else {
		k = math.Sqrt(math.Max(0, 1-sq(dz/headRZB)))
		jaw = 1 - 0.28*sq(-dz/headRZB)
	}
	rx := headRXB * k
	if math.Cos(theta) > 0 {
		rx = headRXF * k
	}
	ry := headRY * k * jaw
	if math.Cos(theta) > 0 {
		rx *= 1 - 0.12*sq(math.Max(0, -dz)/headRZB)
	}
	return rx, ry
}

func headUV(theta, z float64) (float64, float64) {
	a := deg(theta)
	var u float64
	if math.Abs(a) <= 60 {
		u = 128 + a/60*96
	} else {
		u = 128 + math.Copysign(96+(math.Abs(a)-60)/120*31.5, a)
	}
	v := (headC[2] + headRZT - z) / (headRZT + headRZB) * 176
	return u / 256, clampf(v, 0, 175.5) / 256
}

func addDracoHead(m *mesh, skel *skeleton, psk string) error {
	dsk, err := loadSkeleton(psk)
	if err != nil {
		return err
	}
	d, ch := dsk.data, dsk.ch
	for _, n := range []string{"PNTS0000", "VTXW0000", "FACE0000", "RAWWEIGHTS"} {
		if _, ok := ch[n]; !ok {
			return errors.New("skDracoMesh.psk: missing " + n)
		}
	}
	po, wc, fc, rc := ch["PNTS0000"], ch["VTXW0000"], ch["FACE0000"], ch["RAWWEIGHTS"]
	le := binary.LittleEndian
	P := make([]v3, po.count)
	for i := range P {
		o := po.off + i*12
		P[i] = v3{f32(d, o), f32(d, o+4), f32(d, o+8)}
	}
	type dw struct {
		p    int
		u, v float64
	}
	W := make([]dw, wc.count)
	for i := range W {
		o := wc.off + i*wc.size
		W[i] = dw{int(le.Uint16(d[o:])), f32(d, o+4), f32(d, o+8)}
	}
	type df struct{ w [3]int }
	var faces []df
	for i := 0; i < fc.count; i++ {
		o := fc.off + i*fc.size
		if d[o+6] == 2 {
			faces = append(faces, df{[3]int{int(le.Uint16(d[o:])), int(le.Uint16(d[o+2:])), int(le.Uint16(d[o+4:]))}})
		}
	}
	infl := map[int][]bw{}
	for i := 0; i < rc.count; i++ {
		o := rc.off + i*rc.size
		w := f32(d, o)
		pi := int(int32(le.Uint32(d[o+4:])))
		b := int(int32(le.Uint32(d[o+8:])))
		if b < 0 || b >= len(dsk.names) {
			return errors.New("skDracoMesh.psk: bad weight")
		}
		infl[pi] = append(infl[pi], B(dsk.names[b], w))
	}
	hbD, hbH := dsk.at("bip01 Head"), skel.at("bip01 Head")
	usedSet := map[int]bool{}
	for _, f := range faces {
		for _, w := range f.w {
			if w >= len(W) || W[w].p >= len(P) {
				return errors.New("skDracoMesh.psk: bad face")
			}
			usedSet[W[w].p] = true
		}
	}
	var used []int
	for pi := range usedSet {
		used = append(used, pi)
	}
	sort.Ints(used)
	remap := map[int]int{}
	for _, pi := range used {
		var p v3
		for k := 0; k < 3; k++ {
			p[k] = hbH[k] + (P[pi][k]-hbD[k])*dracoScale
		}
		x, y, z := p[0], p[1], p[2]
		if x > 0 { // feminine lower face: slightly narrower jaw, soft chin
			t := smooth(72.6, 66.8, z)
			y *= 1 - 0.08*t
			chin := smooth(69.6, 67.2, z) * (1 - math.Min(1, math.Abs(y)/2.6))
			z -= 0.18 * chin
			x += 0.08 * chin
			if z > 70.8 && z < 72.8 && x > 6.6 && math.Abs(y) < 1.2 {
				x -= 0.25 // smaller nose
			}
		} else {
			y *= 1 - 0.03*smooth(72.0, 67.0, z)
		}
		ws, ok := infl[pi]
		if !ok {
			ws = []bw{B("bip01 Head", 1)}
		}
		var ws2 []bw
		for _, x := range ws {
			name := x.bone
			if _, ok := skel.index[strings.ToLower(name)]; !ok {
				name = "bip01 Head"
			}
			ws2 = append(ws2, B(name, x.w))
		}
		remap[pi] = m.point(v3{x, y, z}, ws2)
	}
	wmap := map[int]int{}
	for _, f := range faces {
		var ids [3]int
		for k, w := range f.w {
			id, ok := wmap[w]
			if !ok {
				id = m.wedge(remap[W[w].p], W[w].u, W[w].v, mFace)
				wmap[w] = id
			}
			ids[k] = id
		}
		m.faces = append(m.faces, face{ids[0], ids[1], ids[2], mFace, 3})
	}
	return nil
}

// addHermioneHands copies Hermione's hands with their fingers onto
// Draconia: every triangle touching a hand or finger bone (the wrist ones
// also reach the forearm). Each point keeps its place relative to its main
// bone (Hermione's bone -> Harry's same bone) and its weights, so the
// fingers move with the animations. Her hands are partly single sheets
// that her material shows from both sides, so every triangle is added
// with both sides.
func addHermioneHands(m *mesh, skel *skeleton, psk string) error {
	hsk, err := loadSkeleton(psk)
	if err != nil {
		return err
	}
	d, ch := hsk.data, hsk.ch
	for _, n := range []string{"PNTS0000", "VTXW0000", "FACE0000", "RAWWEIGHTS"} {
		if _, ok := ch[n]; !ok {
			return errors.New("skhermioneMesh.psk: missing " + n)
		}
	}
	po, wc, fc, rc := ch["PNTS0000"], ch["VTXW0000"], ch["FACE0000"], ch["RAWWEIGHTS"]
	le := binary.LittleEndian
	isHand := func(name string) bool {
		n := strings.ToLower(name)
		return strings.HasPrefix(n, "bip01 l hand") || strings.HasPrefix(n, "bip01 r hand") ||
			strings.HasPrefix(n, "bip01 l finger") || strings.HasPrefix(n, "bip01 r finger")
	}
	type infl struct {
		ws   []bw
		main int
		best float64
	}
	inf := map[int]*infl{}
	for i := 0; i < rc.count; i++ {
		o := rc.off + i*rc.size
		w := f32(d, o)
		pi := int(int32(le.Uint32(d[o+4:])))
		b := int(int32(le.Uint32(d[o+8:])))
		if b < 0 || b >= len(hsk.names) || pi < 0 || pi >= po.count {
			return errors.New("skhermioneMesh.psk: bad weight")
		}
		x := inf[pi]
		if x == nil {
			x = &infl{main: -1}
			inf[pi] = x
		}
		x.ws = append(x.ws, B(hsk.names[b], w))
		if w > x.best {
			x.best, x.main = w, b
		}
	}
	onHand := func(pi int) bool {
		x := inf[pi]
		return x != nil && x.main >= 0 && isHand(hsk.names[x.main])
	}
	type hw struct {
		p    int
		u, v float64
	}
	W := make([]hw, wc.count)
	for i := range W {
		o := wc.off + i*wc.size
		W[i] = hw{int(le.Uint16(d[o:])), f32(d, o+4), f32(d, o+8)}
	}
	remap := map[int]int{}
	wmap := map[int]int{}
	for i := 0; i < fc.count; i++ {
		o := fc.off + i*fc.size
		ws := [3]int{int(le.Uint16(d[o:])), int(le.Uint16(d[o+2:])), int(le.Uint16(d[o+4:]))}
		ok := false
		for _, w := range ws {
			if w >= len(W) || W[w].p >= po.count || inf[W[w].p] == nil {
				return errors.New("skhermioneMesh.psk: bad face")
			}
			ok = ok || onHand(W[w].p)
		}
		if !ok {
			continue
		}
		var ids [3]int
		for k, w := range ws {
			pi := W[w].p
			if _, done := remap[pi]; !done {
				x := inf[pi]
				o := po.off + pi*12
				p := v3{f32(d, o), f32(d, o+4), f32(d, o+8)}
				hb := x.main
				sb := skel.bone(hsk.names[hb])
				hq := hsk.rot[hb]
				local := qrot(quat{-hq[0], -hq[1], -hq[2], hq[3]}, vsub(p, hsk.pos[hb]))
				np := vadd(skel.pos[sb], qrot(skel.rot[sb], local))
				var ws2 []bw
				for _, y := range x.ws {
					name := y.bone
					if _, ok := skel.index[strings.ToLower(name)]; !ok {
						name = hsk.names[hb]
					}
					ws2 = append(ws2, B(name, y.w))
				}
				remap[pi] = m.point(np, ws2)
			}
			id, seen := wmap[w]
			if !seen {
				id = m.wedge(remap[pi], W[w].u, W[w].v, mHand)
				wmap[w] = id
			}
			ids[k] = id
		}
		m.faces = append(m.faces, face{ids[0], ids[1], ids[2], mHand, 1}, face{ids[0], ids[2], ids[1], mHand, 1})
	}
	if len(wmap) == 0 {
		return errors.New("skhermioneMesh.psk: no hands found")
	}
	return nil
}

// DraconiaInputs are files exported from the player's own game.
type DraconiaInputs struct {
	HarryPSK, DracoPSK, DracoFaceBMP string
	HermionePSK, HermioneSkinBMP     string // her hands
}

// BuildDraconia writes <out>/Models/skDraconia2.psk and
// <out>/Textures/skDraconia2Tex0..4.bmp.
func BuildDraconia(in DraconiaInputs, outDir string) (points, faces int, err error) {
	defer func() {
		if r := recover(); r != nil {
			if b, ok := r.(boneMissing); ok {
				err = fmt.Errorf("bone %q not found (unexpected game files)", string(b))
				return
			}
			panic(r)
		}
	}()
	skel, err := loadSkeleton(in.HarryPSK)
	if err != nil {
		return 0, 0, err
	}
	m := &mesh{skel: skel}
	if err := addDracoHead(m, skel, in.DracoPSK); err != nil {
		return 0, 0, err
	}
	buildHeadPoints(m)
	buildNeck(m)
	buildTorso(m)
	buildSkirt(m)
	for _, side := range []string{"L", "R"} {
		buildLeg(m, skel, side)
	}
	for _, side := range []string{"L", "R"} {
		buildArm(m, skel, side)
	}
	if err := addHermioneHands(m, skel, in.HermionePSK); err != nil {
		return 0, 0, err
	}
	buildRobe(m, skel)
	buildHair(m)

	models, textures := filepath.Join(outDir, "Models"), filepath.Join(outDir, "Textures")
	if err := os.MkdirAll(models, 0o755); err != nil {
		return 0, 0, err
	}
	if err := os.MkdirAll(textures, 0o755); err != nil {
		return 0, 0, err
	}
	mats := []string{"skDraconia2Tex0", "skDraconia2Tex1", "skDraconia2Tex2", "skDraconia2Tex3", "skDraconia2Tex4", "skDraconia2Tex5"}
	tex := func(i int) string { return filepath.Join(textures, fmt.Sprintf("skDraconia2Tex%d.bmp", i)) }
	if err := paintFace(in.DracoFaceBMP, tex(4)); err != nil {
		return 0, 0, err
	}
	skin, err := os.ReadFile(in.HermioneSkinBMP)
	if err != nil {
		return 0, 0, err
	}
	if err := os.WriteFile(tex(5), skin, 0o644); err != nil {
		return 0, 0, err
	}
	if err := m.write(filepath.Join(models, "skDraconia2.psk"), mats); err != nil {
		return 0, 0, err
	}
	for i, fn := range []func(string) error{paintBody, paintRobe, paintHair, paintUniform} {
		if err := fn(tex(i)); err != nil {
			return 0, 0, err
		}
	}
	return len(m.points), len(m.faces), nil
}

// The painted-head sphere is not drawn (Draco's head is used), but its
// points stay in the model so the result matches the original recipe.
func buildHeadPoints(m *mesh) {
	segs, rings := 28, 18
	for r := 0; r <= rings; r++ {
		phi := math.Pi * (0.0005 + 0.999*float64(r)/float64(rings))
		rz := headRZB
		if phi < math.Pi/2 {
			rz = headRZT
		}
		z := headC[2] + math.Cos(phi)*rz
		for c := 0; c < segs; c++ {
			th := -math.Pi + 2*math.Pi*float64(c)/float64(segs)
			rx, ry := headRadius(th, z)
			rr := 1.0 + 0.16*math.Exp(-sq(deg(th)/7.5)-sq((z-71.2)/1.0))
			x := headC[0] + rx*rr*math.Cos(th)
			y := headC[1] + ry*math.Sin(th)
			hw := smooth(66.0, 69.0, z)
			m.point(v3{x, y, z}, []bw{B("bip01 Head", hw), B("bip01 Neck", 1-hw)})
		}
	}
}

func buildNeck(m *mesh) {
	var P [][]int
	var UV [][]uv
	for r, z := range []float64{61.0, 63.5, 66.0, 68.5} {
		var row []int
		var uvr []uv
		for c := 0; c < 13; c++ {
			th := 2 * math.Pi * float64(c) / 12
			if c < 12 {
				x, y := 0.3+2.1*math.Cos(th), 2.15*math.Sin(th)
				w := []bw{B("bip01 Spine2", 1-smooth(61, 64, z)), B("bip01 Neck", smooth(61, 64, z)*(1-smooth(66, 68.5, z))),
					B("bip01 Head", smooth(66, 68.5, z))}
				row = append(row, m.point(v3{x, y, z}, w))
			}
			uvr = append(uvr, uv{0.06 + 0.3*float64(c)/12, 0.72 + 0.05*float64(r)})
		}
		P = append(P, row)
		UV = append(UV, uvr)
	}
	m.grid(P, UV, mBody, func(c v3) *v3 { return out(v3{c[0] - 0.3, c[1], 0}) }, true, 1)
}

func torsoWeights(z, y float64) []bw {
	type sp struct {
		b string
		z float64
	}
	spine := []sp{{"bip01 Pelvis", 40.0}, {"bip01 Spine", 44.4}, {"bip01 Spine1", 51.1}, {"bip01 Spine2", 58.3}, {"bip01 Neck", 65.0}}
	var w []bw
	for i := 0; i+1 < len(spine); i++ {
		a, b := spine[i], spine[i+1]
		if a.z <= z && z <= b.z {
			t := (z - a.z) / (b.z - a.z)
			w = []bw{B(a.b, 1-t), B(b.b, t)}
			break
		}
	}
	if w == nil {
		if z < 40 {
			w = []bw{B(spine[0].b, 1)}
		} else {
			w = []bw{B(spine[len(spine)-1].b, 1)}
		}
	}
	if z > 58 && math.Abs(y) > 3 {
		k := 0.55 * smooth(3, 6.5, math.Abs(y)) * smooth(58, 61, z)
		for i := range w {
			w[i].w *= 1 - k
		}
		side := "R"
		if y > 0 {
			side = "L"
		}
		w = append(w, B("bip01 "+side+" Clavicle", k))
	}
	return w
}

func buildTorso(m *mesh) {
	torso := [][5]float64{ // z, cx, rx front, rx back, ry
		{65.2, 0.1, 2.1, 2.2, 2.5}, {63.6, -0.1, 2.9, 3.2, 5.2}, {62.2, -0.2, 3.4, 3.6, 7.0},
		{59.5, 0.1, 4.2, 3.8, 6.6}, {57.0, 0.3, 4.7, 3.8, 6.3}, {55.0, 0.4, 4.9, 3.7, 6.0},
		{52.5, 0.3, 4.4, 3.6, 5.5}, {49.5, 0.1, 3.9, 3.5, 5.1}, {46.5, 0.0, 3.7, 3.5, 4.95},
		{43.0, -0.2, 4.1, 4.2, 5.9}, {39.0, -0.2, 4.3, 4.5, 6.3}}
	segs := 32
	var P [][]int
	var UV [][]uv
	for _, k := range torso {
		z, cx, rxf, rxb, ry := k[0], k[1], k[2], k[3], k[4]
		var row []int
		var uvr []uv
		for c := 0; c <= segs; c++ {
			th := -math.Pi + 2*math.Pi*float64(c)/float64(segs)
			if c < segs {
				rx := rxb
				if math.Cos(th) > 0 {
					rx = rxf
				}
				x, y := cx+rx*math.Cos(th), ry*math.Sin(th)
				if math.Cos(th) > 0 { // bust
					for _, by := range []float64{2.5, -2.5} {
						x += 1.45 * math.Cos(th) * math.Exp(-sq((y-by)/2.0)-sq((z-55.6)/2.4))
					}
				}
				row = append(row, m.point(v3{x, y, z}, torsoWeights(z, y)))
			}
			uvr = append(uvr, uv{float64(c) / float64(segs), clampf((66-z)/28*160, 0, 160) / 256})
		}
		P = append(P, row)
		UV = append(UV, uvr)
	}
	m.grid(P, UV, mUniform, func(c v3) *v3 { return out(v3{c[0], c[1], 0.15}) }, true, 1)
}

func buildSkirt(m *mesh) {
	skirt := [][3]float64{{46.5, 4.0, 5.3}, {42.0, 4.9, 6.7}, {37.0, 5.9, 7.7}, {32.0, 6.8, 8.6}, {28.5, 7.3, 9.1}}
	segs := 32
	var P [][]int
	var UV [][]uv
	for r, k := range skirt {
		z, rx, ry := k[0], k[1], k[2]
		var row []int
		var uvr []uv
		for c := 0; c <= segs; c++ {
			th := -math.Pi + 2*math.Pi*float64(c)/float64(segs)
			if c < segs {
				pleat := 1 + 0.06*(float64(r)/4)*math.Cos(16*th)
				x, y := -0.1+rx*pleat*math.Cos(th), ry*pleat*math.Sin(th)
				side := smooth(-0.6, 0.6, math.Sin(th))
				low := smooth(44, 30, z)
				w := []bw{B("bip01 Pelvis", 1-0.65*low), B("bip01 L Thigh", 0.65*low*side), B("bip01 R Thigh", 0.65*low*(1-side))}
				row = append(row, m.point(v3{x, y, z}, w))
			}
			uvr = append(uvr, uv{float64(c) / float64(segs), (160 + (46.5-z)/18*95) / 256})
		}
		P = append(P, row)
		UV = append(UV, uvr)
	}
	skOut := func(c v3) *v3 { return out(v3{c[0] + 0.2, c[1], 0}) }
	m.grid(P, UV, mUniform, skOut, true, 1)
	m.grid(m.inset(P, skOut), UV, mUniform, func(c v3) *v3 { return out(vmul(*skOut(c), -1)) }, true, 1) // inside
}

func ringBasis(direction v3) (v3, v3, v3) {
	a := vnorm(direction)
	s := vsub(v3{1, 0, 0}, vmul(a, a[0]))
	if vdot(s, s) < 1e-4 {
		s = vsub(v3{0, 1, 0}, vmul(a, a[1]))
	}
	s = vnorm(s)
	return a, s, vcross(a, s)
}

func nearest(centers []v3) outFn {
	return func(c v3) *v3 {
		best := 0
		for i := range centers {
			if vdot(vsub(c, centers[i]), vsub(c, centers[i])) < vdot(vsub(c, centers[best]), vsub(c, centers[best])) {
				best = i
			}
		}
		return out(vsub(c, centers[best]))
	}
}

func buildLeg(m *mesh, skel *skeleton, side string) {
	S := skel.at
	thigh, calf, foot := S("bip01 "+side+" Thigh"), S("bip01 "+side+" Calf"), S("bip01 "+side+" Foot")
	sgn := 1.0
	if side == "R" {
		sgn = -1
	}
	keys := [][2]float64{{38.0, 3.3}, {33.0, 3.15}, {28.0, 2.8}, {23.0, 2.15}, {17.0, 2.45}, {12.0, 2.15}, {8.0, 1.65}, {4.0, 1.45}}
	segs := 12
	var P [][]int
	var UV [][]uv
	for r, k := range keys {
		z, radius := k[0], k[1]
		var c v3
		var w []bw
		if z >= calf[2] {
			t := (thigh[2] - z) / (thigh[2] - calf[2])
			c = lerp3(thigh, calf, t)
			w = []bw{B("bip01 "+side+" Thigh", 1-smooth(0.85, 1.0, t)), B("bip01 "+side+" Calf", smooth(0.85, 1.0, t))}
		} else {
			t := (calf[2] - z) / (calf[2] - foot[2])
			c = lerp3(calf, foot, t)
			w = []bw{B("bip01 "+side+" Calf", 1-smooth(0.85, 1.0, t)), B("bip01 "+side+" Foot", smooth(0.85, 1.0, t))}
		}
		c = v3{c[0] + 0.4, c[1], z}
		var row []int
		var uvr []uv
		for kk := 0; kk <= segs; kk++ {
			th := 2 * math.Pi * float64(kk) / float64(segs)
			if kk < segs {
				row = append(row, m.point(v3{c[0] + radius*math.Cos(th), c[1] + radius*0.95*math.Sin(th), z}, w))
			}
			uvr = append(uvr, uv{(128 + 64*float64(kk)/float64(segs)) / 256, (176 + 80*float64(r)/float64(len(keys)-1)) / 256})
		}
		P = append(P, row)
		UV = append(UV, uvr)
	}
	m.grid(P, UV, mBody, func(cen v3) *v3 {
		return out(v3{cen[0] - foot[0] - 0.4, cen[1] - lerp(thigh[1], foot[1], 0.5), 0})
	}, true, 1)

	// Shoe: a rounded box along X from heel to toe.
	y0 := foot[1] + 0.2*sgn
	xs := []float64{-3.0, -1.5, 1.0, 3.5, 6.0, 8.2, 9.3}
	tops := []float64{3.7, 4.8, 4.5, 3.0, 2.6, 2.1, 1.3}
	wids := []float64{1.6, 1.9, 2.0, 2.1, 2.05, 1.7, 0.9}
	P, UV = nil, nil
	for r, x := range xs {
		top, wid := tops[r], wids[r]
		w := []bw{B("bip01 "+side+" Foot", 1-smooth(2.5, 5.0, x)), B("bip01 "+side+" Toe0", smooth(2.5, 5.0, x))}
		var row []int
		var uvr []uv
		for k := 0; k < 13; k++ {
			th := 2 * math.Pi * float64(k) / 12
			if k < 12 {
				cy, sz := math.Sin(th), math.Cos(th)
				yy := y0 + wid*math.Copysign(math.Pow(math.Abs(cy), 0.6), cy)
				zz := top/2 + top/2*math.Copysign(math.Pow(math.Abs(sz), 0.6), sz)
				row = append(row, m.point(v3{x, yy, zz}, w))
			}
			uvr = append(uvr, uv{(192 + 64*float64(k)/12) / 256, (176 + 80*float64(r)/float64(len(xs)-1)) / 256})
		}
		P = append(P, row)
		UV = append(UV, uvr)
	}
	m.grid(P, UV, mBody, func(cen v3) *v3 { return out(v3{0, cen[1] - y0, cen[2] - 1.8}) }, true, 1)
	for _, cap := range []struct {
		r    int
		sgnx float64
	}{{0, -1}, {len(xs) - 1, 1}} {
		zsum := 0.0
		for _, p := range P[cap.r] {
			zsum += m.points[p][2]
		}
		ci := m.point(v3{xs[cap.r], y0, zsum / 12}, m.weightsOf(P[cap.r][0]))
		cw := m.wedge(ci, 224.0/256, 216.0/256, mBody)
		for k := 0; k < 12; k++ {
			a := m.wedge(P[cap.r][k], 224.0/256, 210.0/256, mBody)
			b := m.wedge(P[cap.r][(k+1)%12], 226.0/256, 210.0/256, mBody)
			m.tri(cw, a, b, mBody, out(v3{cap.sgnx, 0, 0}), 1)
		}
	}
}

func buildArm(m *mesh, skel *skeleton, side string) {
	S := skel.at
	sgn := 1.0
	if side == "R" {
		sgn = -1
	}
	up, fore, hand := S("bip01 "+side+" UpperArm"), S("bip01 "+side+" Forearm"), S("bip01 "+side+" Hand")
	start := v3{-0.4, 4.4 * sgn, 61.8}
	dEnd := vnorm(vsub(hand, fore))
	end := vadd(hand, vmul(dEnd, 0.9))
	path := []v3{start, up, fore, hand, end}
	keys := [][2]float64{{0.0, 3.0}, {1.0, 2.9}, {1.5, 2.65}, {2.0, 2.45}, {2.5, 2.75}, {3.0, 3.35}, {4.0, 3.7}}
	segs := 12
	clav, upper, forearm := "bip01 "+side+" Clavicle", "bip01 "+side+" UpperArm", "bip01 "+side+" Forearm"
	var P [][]int
	var UV [][]uv
	var centers []v3
	for r, k := range keys {
		t, radius := k[0], k[1]
		i := min(int(t), len(path)-2)
		c := lerp3(path[i], path[i+1], t-float64(i))
		_, s, tt := ringBasis(vsub(path[min(i+1, 4)], path[i]))
		var w []bw
		switch {
		case t <= 1.0:
			w = []bw{B(clav, 1-t), B(upper, t)}
		case t <= 2.0:
			kk := smooth(1.75, 2.0, t)
			w = []bw{B(upper, 1-kk), B(forearm, kk)}
		default:
			w = []bw{B(forearm, 1)}
		}
		var row []int
		var uvr []uv
		for kk := 0; kk <= segs; kk++ {
			th := 2 * math.Pi * float64(kk) / float64(segs)
			if kk < segs {
				droop := 1 + 0.25*math.Max(0, t-2.4)*math.Max(0, -math.Sin(th))
				p := vadd(c, vadd(vmul(s, radius*math.Cos(th)), vmul(tt, radius*droop*math.Sin(th))))
				row = append(row, m.point(p, w))
			}
			uvr = append(uvr, uv{(192 + 62*float64(kk)/float64(segs)) / 256, (4 + 248*float64(r)/float64(len(keys)-1)) / 256})
		}
		P = append(P, row)
		UV = append(UV, uvr)
		centers = append(centers, c)
	}
	outFnArm := nearest(centers)
	m.grid(P, UV, mRobe, outFnArm, true, 1)
	var UVi [][]uv
	for r := range keys {
		var row []uv
		for k := 0; k <= segs; k++ {
			row = append(row, uv{(128 + 62*float64(k)/float64(segs)) / 256, (4 + 248*float64(r)/float64(len(keys)-1)) / 256})
		}
		UVi = append(UVi, row)
	}
	m.grid(m.inset(P, outFnArm), UVi, mRobe, func(c v3) *v3 { return out(vmul(*outFnArm(c), -1)) }, true, 1) // lining

	// The hand itself is Hermione's (addHermioneHands).
}

var robeKeys = [][]float64{ // z, cx, rx front, rx back, ry, half gap (deg)
	{66.0, -0.7, 2.8, 3.5, 3.8, 40},
	{63.2, -0.7, 4.0, 4.6, 8.0, 33},
	{58.5, -0.3, 5.6, 4.7, 7.6, 31},
	{55.0, -0.2, 6.0, 4.6, 7.3, 32},
	{52.0, -0.2, 5.8, 4.6, 7.0, 33},
	{45.0, -0.4, 5.8, 5.3, 7.3, 37},
	{36.0, -0.8, 7.0, 7.0, 9.0, 43},
	{24.0, -1.0, 8.3, 8.6, 10.4, 49},
	{12.0, -1.3, 9.3, 9.9, 11.4, 54},
	{6.5, -1.5, 9.7, 10.5, 11.9, 56}}

type chain struct {
	a     float64
	bones []string
}

// Harry's robe bones (continuous angle, 0 = front, +Y side first).
var robeChains = []chain{
	{81, []string{"Cloak01 Ponytail1", "Cloak01 Ponytail11", "Cloak01 Ponytail12", "Cloak01 Ponytail13", "Cloak01 Ponytail14"}},
	{132, []string{"Cloak02 Ponytail1", "Cloak02 Ponytail11", "Cloak02 Ponytail12", "Cloak02 Ponytail13", "Cloak02 Ponytail14"}},
	{180, []string{"Cloak01 Tail", "Cloak01 Tail1", "Cloak01 Tail2", "Cloak01 Tail3", "Cloak01 Tail4"}},
	{228, []string{"Cloak02 Ponytail2", "Cloak02 Ponytail21", "Cloak02 Ponytail22", "Cloak02 Ponytail23", "Cloak02 Ponytail24"}},
	{279, []string{"Cloak01 Ponytail2", "Cloak01 Ponytail21", "Cloak01 Ponytail22", "Cloak01 Ponytail23", "Cloak01 Ponytail24"}}}

func chainWeights(skel *skeleton, bones []string, z float64) []bw {
	joints := make([]float64, len(bones))
	for i, b := range bones {
		joints[i] = skel.at(b)[2]
	}
	for k := range bones {
		lower := -99.0
		if k+1 < len(joints) {
			lower = joints[k+1]
		}
		if z > lower {
			if k > 0 && z > joints[k]-1.5 {
				t := smooth(joints[k]-1.5, joints[k]+1.5, z)
				return []bw{B(bones[k], 1-t), B(bones[k-1], t)}
			}
			return []bw{B(bones[k], 1)}
		}
	}
	return []bw{B(bones[len(bones)-1], 1)}
}

func robeWeights(skel *skeleton, z, a, y float64) []bw {
	upper := torsoWeights(math.Min(z, 64.5), y)
	if z >= 46.5 {
		return upper
	}
	var lw []bw
	n := len(robeChains)
	switch {
	case a <= robeChains[0].a:
		lw = chainWeights(skel, robeChains[0].bones, z)
	case a >= robeChains[n-1].a:
		lw = chainWeights(skel, robeChains[n-1].bones, z)
	default:
		for i := 0; i+1 < n; i++ {
			c0, c1 := robeChains[i], robeChains[i+1]
			if c0.a <= a && a <= c1.a {
				t := (a - c0.a) / (c1.a - c0.a)
				for _, x := range chainWeights(skel, c0.bones, z) {
					lw = append(lw, B(x.bone, x.w*(1-t)))
				}
				for _, x := range chainWeights(skel, c1.bones, z) {
					lw = append(lw, B(x.bone, x.w*t))
				}
				break
			}
		}
	}
	t := smooth(46.5, 42.5, z)
	var out []bw
	for _, x := range upper {
		out = append(out, B(x.bone, x.w*(1-t)))
	}
	for _, x := range lw {
		out = append(out, B(x.bone, x.w*t))
	}
	return out
}

// robeU: continuous angle a (gap..360-gap) -> u in 0..0.5; front panels get more room.
func robeU(a, gap float64) float64 {
	span := 360 - 2*gap
	s := (a - gap) / span
	f := 40.0 / span
	if s < f {
		return 0.5 * 0.25 * s / f
	}
	if s > 1-f {
		return 0.5 * (0.75 + 0.25*(s-(1-f))/f)
	}
	return 0.5 * (0.25 + 0.5*(s-f)/(1-2*f))
}

func buildRobe(m *mesh, skel *skeleton) {
	var zs []float64
	for i := 0; i+1 < len(robeKeys); i++ {
		a, b := robeKeys[i][0], robeKeys[i+1][0]
		n := max(1, int(math.RoundToEven((a-b)/3.6)))
		for k := 0; k < n; k++ {
			zs = append(zs, lerp(a, b, float64(k)/float64(n)))
		}
	}
	zs = append(zs, robeKeys[len(robeKeys)-1][0])
	cols := 30
	var P [][]int
	var UV, UVi [][]uv
	for _, z := range zs {
		kf := keyframes(robeKeys, z)
		cx, rxf, rxb, ry, gap := kf[0], kf[1], kf[2], kf[3], kf[4]
		var row []int
		var uvr, uvi []uv
		for c := 0; c <= cols; c++ {
			a := gap + (360-2*gap)*float64(c)/float64(cols)
			th := rad(a)
			rx := rxb
			if math.Cos(th) > 0 {
				rx = rxf
			}
			wave := 1 + 0.035*smooth(44, 10, z)*math.Sin(rad(a)*9)
			x, y := cx+rx*wave*math.Cos(th), ry*wave*math.Sin(th)
			edge := math.Max(0, 1-float64(min(c, cols-c))/2.5) // front edges fall a bit forward
			x += 0.35 * edge
			row = append(row, m.point(v3{x, y, z}, robeWeights(skel, z, a, y)))
			v := clamp01((66.0-z)/(66.0-6.5)) * 0.99
			uvr = append(uvr, uv{robeU(a, gap), v})
			uvi = append(uvi, uv{0.5 + 0.25*float64(c)/float64(cols), v})
		}
		P = append(P, row)
		UV = append(UV, uvr)
		UVi = append(UVi, uvi)
	}
	fn := func(cen v3) *v3 {
		cx := keyframes(robeKeys, cen[2])[0]
		return out(v3{cen[0] - cx, cen[1], 0})
	}
	m.grid(P, UV, mRobe, fn, false, 1)
	m.grid(m.inset(P, fn), UVi, mRobe, func(c v3) *v3 { return out(vmul(*fn(c), -1)) }, false, 1)
}

// ---- hair -------------------------------------------------------------------

func hairWeights(z float64, frontSide int) []bw {
	if z >= 67 {
		return []bw{B("bip01 Head", 1)}
	}
	hw := 0.4 + 0.6*smooth(50, 67, z)
	rest := 1 - hw
	if frontSide != 0 {
		side := "R"
		if frontSide > 0 {
			side = "L"
		}
		return []bw{B("bip01 Head", hw), B("bip01 "+side+" Clavicle", rest*0.6), B("bip01 Spine2", rest*0.4)}
	}
	return []bw{B("bip01 Head", hw), B("bip01 Neck", rest*0.45), B("bip01 Spine2", rest*0.55)}
}

// scalp: point on the head at height z, pushed outward by extra.
func scalp(theta, z, extra float64) v3 {
	zc := math.Min(z, headC[2]+headRZT-0.05)
	rx, ry := headRadius(theta, zc)
	p := v3{headC[0] + rx*math.Cos(theta), headC[1] + ry*math.Sin(theta), zc}
	return vadd(p, vmul(vnorm(vsub(p, headC)), extra))
}

func capExtra(theta float64) float64 { return 0.30 + 0.25*(1-math.Cos(theta))/2 }

// hairlinePhi: polar angle (deg from top) where the scalp hair ends.
func hairlinePhi(theta float64) float64 {
	k := math.Pow((1-math.Cos(theta))/2, 0.75)
	return 57 + (143-57)*k
}

func buildHair(m *mesh) {
	rnd := newPyRandom(1999)
	cz := headC[2]

	// Scalp cap.
	segs, rows := 32, 9
	var P [][]int
	var UV [][]uv
	for r := 0; r <= rows; r++ {
		var row []int
		var uvr []uv
		for c := 0; c <= segs; c++ {
			th := -math.Pi + 2*math.Pi*float64(c)/float64(segs)
			phi := rad(hairlinePhi(th) * (0.02 + 0.98*float64(r)/float64(rows)))
			rz := headRZB
			if phi < math.Pi/2 {
				rz = headRZT
			}
			z := cz + math.Cos(phi)*rz
			if c < segs {
				p := scalp(th, z, capExtra(th))
				row = append(row, m.point(p, hairWeights(p[2], 0)))
			}
			uvr = append(uvr, uv{(float64(c)/float64(segs))*0.98 + 0.01, 0.02 + 0.30*float64(r)/float64(rows)})
		}
		P = append(P, row)
		UV = append(UV, uvr)
	}
	m.grid(P, UV, mHair, func(c v3) *v3 { return out(vsub(c, headC)) }, true, 2)

	drape := func(aDeg, z, off float64) v3 {
		th := rad(aDeg)
		offTop := off * smooth(78.5, 73.0, z) // layers lie flat at the crown
		hp := scalp(th, math.Max(z, cz-2), capExtra(th)+0.1+offTop)
		if z > cz-2 {
			z = hp[2]
		}
		rxb := lerp(5.6, 5.0, smooth(62, 48, z)) + off
		rxf := 5.0 + off
		ry := lerp(8.5, 7.3, smooth(62, 48, z)) + off
		rx := rxb
		if math.Cos(th) > 0 {
			rx = rxf
		}
		lowX, lowY := -1.3+rx*math.Cos(th), ry*math.Sin(th)
		t := smooth(70.5, 62.5, z)
		return v3{lerp(hp[0], lowX, t), lerp(hp[1], lowY, t), z}
	}

	strand := func(aC, half, zTop, zEnd, off, ucol float64) {
		rows := 14
		var P [][]int
		var UV [][]uv
		sway := rnd.Uniform(-4, 4)
		for r := 0; r <= rows; r++ {
			s := float64(r) / float64(rows)
			z := lerp(zTop, zEnd, s)
			taper := 1 - 0.55*math.Pow(s, 1.6)
			a := aC + sway*s*s
			var row []int
			var uvr []uv
			for _, f := range []float64{-1, 0, 1} {
				bulge := 0.3 * (1 - math.Abs(f)) * (1 - s*0.5)
				p := drape(a+f*half*taper, z, off+bulge)
				if s > 0.85 { // tips curl very slightly outward
					p = v3{p[0] + (p[0]+1.3)*0.02*(s-0.85)*10, p[1] * (1 + 0.02*(s-0.85)*10), p[2]}
				}
				row = append(row, m.point(p, hairWeights(z, 0)))
				uvr = append(uvr, uv{ucol + 0.11*(f+1)/2, 0.30 + 0.69*s})
			}
			P = append(P, row)
			UV = append(UV, uvr)
		}
		m.hairSheet(P, UV, mHair, 2)
	}

	wrap := func(a float64) float64 { return math.Abs(pymod(a+180, 360) - 180) }
	topZ := func(a float64) float64 { // strands start near the crown
		return cz + lerp(5.6, 6.2, smooth(60, 150, wrap(a)))
	}
	endZ := func(a float64) float64 {
		b := wrap(a) // 0 = front, 180 = back
		if b < 100 {
			return lerp(63.5, 58.0, smooth(65, 100, b))
		}
		return lerp(58.0, 48.5, smooth(100, 150, b))
	}

	// One continuous sheet of hair around the sides and back; strand detail
	// comes from the texture and small ripples. Tips are layered.
	a0, a1, cols, srows := 64.0, 296.0, 40, 16
	ripple := noise1(41, 6)
	ends := make([]float64, cols+1)
	for c := range ends {
		ends[c] = endZ(lerp(a0, a1, float64(c)/float64(cols))) + 1.1*ripple(float64(c)*0.9)
	}
	for c := 0; c < 3; c++ { // soften the front edges
		ends[c] += float64(3-c) * 1.2
		ends[cols-c] += float64(3-c) * 1.2
	}
	P, UV = nil, nil
	for r := 0; r <= srows; r++ {
		s := float64(r) / float64(srows)
		var row []int
		var uvr []uv
		for c := 0; c <= cols; c++ {
			a := lerp(a0, a1, float64(c)/float64(cols))
			z := lerp(topZ(a), ends[c], s)
			wave := 0.18 * math.Sin(float64(c)*1.7) * smooth(0.25, 0.6, s)
			p := drape(a, z, wave)
			if s > 0.88 {
				p = v3{p[0] + (p[0]+1.3)*0.015*(s-0.88)*8, p[1] * (1 + 0.015*(s-0.88)*8), p[2]}
			}
			row = append(row, m.point(p, hairWeights(p[2], 0)))
			uvr = append(uvr, uv{float64(c) / float64(cols), 0.30 + 0.69*s})
		}
		P = append(P, row)
		UV = append(UV, uvr)
	}
	m.hairSheet(P, UV, mHair, 2)
	// A few looser locks on top for depth.
	for i := 0; i < 7; i++ {
		a := 92 + (360-184)*(float64(i)+rnd.Uniform(0.3, 0.7))/7
		zEnd := endZ(a) + rnd.Uniform(-1.5, 0.5)
		ucol := rnd.Uniform(0.0, 0.85)
		strand(a, 9.0, topZ(a)-1.5, zEnd, 0.32, ucol)
	}

	// Face-framing locks; the +Y one reaches the collarbone.
	for _, lk := range []struct{ sgn, length float64 }{{1, 1.0}, {-1, 0.55}} {
		sgn, length := lk.sgn, lk.length
		th0 := rad(56 * sgn)
		p0 := scalp(th0, 77.0, capExtra(th0)+0.1)
		p1 := v3{5.6, 6.3 * sgn, 71.5}
		p2 := v3{4.9, 6.4 * sgn, 65.5}
		p3 := v3{lerp(5.0, 4.4, length), lerp(6.5, 5.1, length) * sgn, lerp(64.0, 56.5, length)}
		rows := 11
		P, UV = nil, nil
		for r := 0; r <= rows; r++ {
			s := float64(r) / float64(rows)
			c := bezier(p0, p1, p2, p3, s)
			dn := vnorm(vsub(bezier(p0, p1, p2, p3, math.Min(1, s+0.02)), bezier(p0, p1, p2, p3, math.Max(0, s-0.02))))
			outward := vnorm(v3{c[0] - 0.5, c[1], 0})
			side := vnorm(vcross(dn, outward))
			wid := 1.25 * (1 - 0.6*math.Pow(s, 1.5))
			var row []int
			var uvr []uv
			for _, f := range []float64{-1, 0, 1} {
				p := vadd(vadd(c, vmul(side, f*wid)), vmul(outward, 0.25*(1-math.Abs(f))))
				row = append(row, m.point(p, hairWeights(p[2], int(sgn))))
				uvr = append(uvr, uv{0.86 + 0.12*(f+1)/2, 0.30 + 0.69*s})
			}
			P = append(P, row)
			UV = append(UV, uvr)
		}
		m.hairSheet(P, UV, mHair, 2)
	}

	// Side-swept fringe across the forehead (+Y direction), above the brows.
	for j, fr := range [][4]float64{{-8, 40, 79.6, 76.4}, {-22, 24, 79.4, 76.9}, {8, 52, 79.0, 75.7}} {
		fa0, fa1, zt, ze := fr[0], fr[1], fr[2], fr[3]
		jj := float64(j)
		rows := 6
		P, UV = nil, nil
		d := v3{0, 1, 0}
		for r := 0; r <= rows; r++ {
			s := float64(r) / float64(rows)
			a := rad(lerp(fa0, fa1, s))
			z := lerp(zt, ze, s*s)
			c := scalp(a, z, capExtra(a)+0.15+0.12*jj)
			a2 := rad(lerp(fa0, fa1, math.Min(1, s+0.05)))
			z2 := lerp(zt, ze, sq(math.Min(1, s+0.05)))
			if s < 0.95 {
				d = vnorm(vsub(scalp(a2, z2, capExtra(a2)+0.15+0.12*jj), c))
			}
			nrm := vnorm(vsub(c, headC))
			side := vnorm(vcross(d, nrm))
			var row []int
			var uvr []uv
			for _, f := range []float64{-1, 0, 1} {
				p := vadd(vadd(c, vmul(side, f*1.1*(1-0.6*s))), vmul(nrm, 0.15*(1-math.Abs(f))))
				row = append(row, m.point(p, hairWeights(p[2], 0)))
				uvr = append(uvr, uv{0.2 + 0.3*jj + 0.1*(f+1)/2, 0.30 + 0.4*s})
			}
			P = append(P, row)
			UV = append(UV, uvr)
		}
		m.hairSheet(P, UV, mHair, 2)
	}
}

// ------------------------------------------------------------- painting ---

func paintBody(path string) error {
	cv := newCanvas(256, 256, cSkin)
	// Head region: everything above the hairline and the back is blond.
	for y := 0; y < 176; y++ {
		for x := 0; x < 256; x++ {
			a := float64(x) - 128
			var th float64
			if math.Abs(a) <= 96 {
				th = a / 96 * 60
			} else {
				th = math.Copysign(60+(math.Abs(a)-96)/31.5*120, a)
			}
			z := headC[2] + headRZT - (float64(y)+0.5)/176*(headRZT+headRZB)
			hl := headC[2] + math.Cos(rad(hairlinePhi(rad(th))))*headRZT
			if z > hl-0.6 || math.Abs(th) > 75 {
				a := 1.0
				if math.Abs(th) <= 75 {
					a = clamp01((z - (hl - 1.4)) / 0.8)
				}
				cv.blend(x, y, cBlond, a)
			}
		}
	}
	// Soft shading on the face sides and under the chin.
	cv.shade(func(x, y int) float64 {
		if y < 176 {
			return 1.0 - 0.10*clamp01((math.Abs(float64(x-128))-40)/50)
		}
		return 1.0
	})
	cv.shade(func(x, y int) float64 {
		if y < 176 {
			return 1.0 - 0.10*clamp01((float64(y)-150)/25)
		}
		return 1.0
	})
	fpos := func(d, z float64) (float64, float64) {
		u, v := headUV(rad(d), z)
		return u * 256, v * 256
	}
	dark := rgb{38, 28, 28}
	for _, s := range []float64{1, -1} {
		ex, ey := fpos(16.5*s, 72.85)
		cv.ellipse(ex, ey, 13.0, 6.6, rgb{250, 250, 248}, 1, 1)
		cv.ellipse(ex-0.8*s, ey+0.4, 6.0, 6.2, rgb{58, 160, 98}, 1, 1)
		cv.ellipse(ex-0.8*s, ey+0.4, 4.0, 4.2, rgb{30, 108, 64}, 1, 1)
		cv.ellipse(ex-0.8*s, ey+0.4, 2.3, 2.4, rgb{12, 16, 14}, 1, 1)
		cv.ellipse(ex-2.4*s, ey-1.6, 1.4, 1.4, rgb{255, 255, 255}, 0.95, 1)
		for i := -12; i <= 12; i++ {
			q := float64(i) / 12
			cv.ellipse(ex+q*13.2, ey-6.4*math.Sqrt(math.Max(0, 1-q*q))-0.3, 1.6, 1.4, dark, 0.95, 1)
		}
		cv.line(ex+12.0*s, ey-2.0, ex+16.0*s, ey-5.0, dark, 1.8, 1)
		cv.line(ex+8.0*s, ey-5.5, ex+11.5*s, ey-8.5, dark, 1.2, 1)
		for i := -10; i <= 10; i++ {
			q := float64(i) / 10
			cv.ellipse(ex+q*12.0, ey+6.2*math.Sqrt(math.Max(0, 1-q*q)), 0.9, 0.7, rgb{186, 136, 126}, 0.55, 1)
		}
		cv.ellipse(ex, ey-9.5, 13, 3.0, rgb{236, 196, 186}, 0.25, 3)
		bx, by := fpos(16.5*s, 74.75)
		for i := -13; i <= 13; i++ {
			q := float64(i) / 13
			cv.ellipse(bx+q*14.0, by-3.0*(1-q*q)+1.4*q*s, 1.5, 1.0, rgb{200, 170, 122}, 0.85, 1)
		}
		cx2, cy2 := fpos(31*s, 70.3)
		cv.ellipse(cx2, cy2, 12, 7, rgb{238, 160, 150}, 0.25, 5)
	}
	nx, ny := fpos(0, 71.0)
	cv.line(nx+3.0, ny-16, nx+4.0, ny-1, rgb{214, 168, 150}, 2.0, 0.35)
	cv.ellipse(nx-2.6, ny+1.5, 1.3, 0.8, rgb{200, 146, 134}, 0.35, 1)
	cv.ellipse(nx+2.6, ny+1.5, 1.3, 0.8, rgb{200, 146, 134}, 0.35, 1)
	cv.ellipse(nx, ny+2.2, 5.0, 1.6, rgb{232, 190, 176}, 0.4, 2)
	mx, my := fpos(0, 69.45)
	cv.ellipse(mx, my-1.0, 13.0, 2.0, rgb{214, 128, 134}, 0.9, 1)
	cv.ellipse(mx, my+1.6, 11.0, 2.4, rgb{226, 146, 150}, 0.9, 1)
	cv.line(mx-13, my+0.1, mx+13, my+0.1, rgb{150, 74, 84}, 1.1, 0.8)
	cv.line(mx+12, my+0.1, mx+15, my-1.4, rgb{165, 100, 104}, 0.9, 0.6)
	cv.ellipse(mx+3.0, my+2.2, 3.5, 0.9, rgb{248, 206, 210}, 0.5, 1)

	// Tights and shoes.
	tn := noise1(5, 6)
	for y := 176; y < 256; y++ {
		for x := 128; x < 192; x++ {
			f := 0.9 + 0.25*math.Exp(-sq((float64(x)-160)/10)) + 0.04*tn(float64(y)/7)
			cv.px[y][x] = scale(cTights, f)
		}
		for x := 192; x < 256; x++ {
			k := 0.0
			if y > 186 {
				k = 1
			}
			cv.px[y][x] = scale(cShoe, 1.0+1.8*math.Exp(-sq((float64(x)-222)/4))*k)
		}
	}
	for i := 0; i < 4; i++ { // knuckle lines
		cv.line(70+float64(i)*9, 236, 72+float64(i)*9, 250, rgb{220, 180, 165}, 1.0, 0.5)
	}
	return cv.save(path)
}

// paintFace: Draco's face texture made feminine. Positions are for his
// 256x256 skDracoTex2 (left eye ~157,120; mouth ~179,157).
func paintFace(src, path string) error {
	cv, err := readBMP(src)
	if err != nil {
		return err
	}
	if cv.w != 256 || cv.h != 256 {
		return errors.New("unexpected skDracoTex2 size")
	}
	for y := 0; y < 256; y++ { // hair: golden -> platinum
		for x := 0; x < 256; x++ {
			p := cv.px[y][x]
			h, s, v := rgbToHSV(p[0]/255, p[1]/255, p[2]/255)
			if 0.07 < h && h < 0.16 && s > 0.42 && !(130 < x && x < 230 && 95 < y && y < 190) {
				cv.px[y][x] = scale(cBlond, 0.55+0.5*v)
			}
		}
	}
	for y := 95; y < 190; y++ { // lighter, smoother skin
		for x := 128; x < 230; x++ {
			p := cv.px[y][x]
			h, s, _ := rgbToHSV(p[0]/255, p[1]/255, p[2]/255)
			if h < 0.1 && s < 0.45 {
				cv.px[y][x] = rgb{math.Min(255, p[0]*1.03+4), math.Min(255, p[1]*1.03+6), math.Min(255, p[2]*1.03+8)}
			}
		}
	}
	for x := 136; x < 218; x++ { // remove the heavy brows
		top := cv.px[97][x]
		for y := 99; y < 114; y++ {
			k := 1 - math.Abs(float64(y)-106.5)/9
			cv.blend(x, y, top, 0.9*clamp01(k*1.6))
		}
	}
	for _, b := range [][2]float64{{157.0, -1}, {198.5, 1}} { // thin, arched brows
		cx, s := b[0], b[1]
		for i := -14; i <= 14; i++ {
			q := float64(i) / 14
			th := 1.3 * (1 - 0.6*math.Abs(q+0.35*s))
			cv.ellipse(cx+q*15, 104.5-3.2*(1-q*q)+0.9*q*s, 1.2, math.Max(0.5, th), rgb{176, 140, 98}, 0.85, 1)
		}
	}
	for _, e := range [][2]float64{{157.5, -1}, {198.75, 1}} { // green iris, lashes
		ex, s := e[0], e[1]
		for y := 112; y < 129; y++ {
			for x := int(ex - 12); x < int(ex+13); x++ {
				p := cv.px[y][x]
				if p[2] > p[0]+6 && p[2] > 60 {
					l := (p[0] + p[1] + p[2]) / 3 / 255
					cv.px[y][x] = rgb{40 * l * 1.6, 150 * l * 1.6, 90 * l * 1.6}
				}
			}
		}
		for i := -12; i <= 12; i++ {
			q := float64(i) / 12
			cv.ellipse(ex+q*11.5, 120-4.6*math.Sqrt(math.Max(0, 1-q*q))-0.6, 1.1, 0.9, rgb{36, 26, 26}, 0.95, 1)
		}
		cv.line(ex+11.0*s, 119.2, ex+13.6*s, 117.4, rgb{36, 26, 26}, 1.2, 0.9)
		cv.ellipse(ex, 113, 12, 2.4, rgb{214, 170, 168}, 0.25, 2)
	}
	for y := 148; y < 167; y++ { // fuller, pink lips
		for x := 156; x < 202; x++ {
			d := sq((float64(x)-178.75)/19) + sq((float64(y)-157)/7.5)
			if d < 1 {
				p := cv.px[y][x]
				if p[0] > p[1]+25 {
					cv.blend(x, y, rgb{214, 108, 124}, 0.55*(1-d)+0.15)
				}
			}
		}
	}
	cv.ellipse(178.75, 159.5, 9, 2.0, rgb{246, 190, 196}, 0.35, 2)
	for _, cx := range []float64{150, 208} { // blush
		cv.ellipse(cx, 140, 11, 7, rgb{240, 150, 150}, 0.20, 5)
	}
	return cv.save(path)
}

func paintRobe(path string) error {
	cv := newCanvas(256, 256, cRobe)
	folds := noise1(11, 5)
	grain := noise1(12, 8)
	for y := 0; y < 256; y++ {
		fy := float64(y)
		for x := 0; x < 256; x++ {
			fx := float64(x)
			switch {
			case x < 128:
				u := fx / 128
				f := 1.0 + 0.55*math.Max(0, folds(u*9+fy/256*0.7))*(0.4+0.6*fy/256) + 0.06*grain(fx*0.7+fy*0.05)
				cv.px[y][x] = scale(cRobe, f)
			case x < 192:
				u := (fx - 128) / 64
				f := 0.75 + 0.35*math.Max(0, folds(u*7+3)) + 0.06*grain(fy*0.3)
				cv.px[y][x] = scale(cLining, f)
			default:
				f := 1.0 + 0.4*math.Max(0, folds((fx-192)/64*5+1.5)) + 0.05*grain(fy*0.4)
				cv.px[y][x] = scale(cRobe, f)
			}
		}
	}
	// Green trim along the front edges and the hem, sleeve cuffs.
	cv.rect(0, 0, 4, 256, cGreen)
	cv.rect(124, 0, 128, 256, cGreen)
	cv.rect(0, 246, 128, 256, cGreen)
	cv.rect(192, 228, 256, 240, cGreen)
	cv.rect(192, 240, 256, 256, cLining)
	// Crest on the left chest (+Y side, front panel).
	gap := keyframes(robeKeys, 56.0)[4]
	u := robeU(gap+15, gap) * 256
	v := (66.0 - 56) / (66 - 6.5) * 256
	cv.ellipse(u, v, 7.5, 9.5, cSilver, 1, 1)
	cv.ellipse(u, v+0.5, 6.3, 8.3, rgb{24, 104, 58}, 1, 1)
	for i := 0; i < 14; i++ {
		t := float64(i) / 13
		cv.ellipse(u+3.0*math.Sin(t*2*math.Pi*1.2), v-6+12*t, 1.0, 1.0, cSilver, 0.9, 1)
	}
	return cv.save(path)
}

func paintHair(path string) error {
	cv := newCanvas(128, 256, cBlond)
	streak := noise1(21, 10)
	fine := noise1(22, 12)
	for y := 0; y < 256; y++ {
		v := float64(y) / 256
		for x := 0; x < 128; x++ {
			u := float64(x) / 128
			f := 1.0 + 0.12*streak(u*18+v*0.8) + 0.07*fine(u*90)
			f -= 0.10 * math.Pow(math.Max(0, math.Sin(u*2*math.Pi*9+0.6*streak(v*3))), 6) // lock edges
			f *= 0.86 + 0.14*smooth(0.0, 0.25, v)                                         // darker roots
			f *= 1.0 + 0.05*math.Exp(-sq((v-0.42)/0.12))                                  // soft shine
			f *= 1.0 + 0.05*smooth(0.7, 1.0, v)                                           // light tips
			cv.px[y][x] = scale(cBlond, f)
		}
	}
	return cv.save(path)
}

// paintUniform: vest, shirt, tie and skirt with shading.
func paintUniform(path string) error {
	cv := newCanvas(256, 256, cVest)
	knit := noise1(31, 6)
	fold := noise1(32, 5)
	for y := 0; y < 160; y++ {
		z := 66 - float64(y)/160*28
		vhalf := 36 * smooth(53.0, 64.5, z)
		for x := 0; x < 256; x++ {
			th := (float64(x)/256 - 0.5) * 360
			front := math.Max(0, math.Cos(rad(th)))
			light := 0.70 + 0.30*front + 0.08*smooth(50, 62, z)
			bust := math.Exp(-sq((th-24)/14)) + math.Exp(-sq((th+24)/14))
			light += 0.12 * bust * math.Exp(-sq((z-57)/2.2))
			light -= 0.22 * bust * math.Exp(-sq((z-52.6)/1.2))
			light -= 0.10 * math.Max(0, fold(th*0.09+z*0.15)) * smooth(51, 44, z)
			rib := -0.07
			if (x/2)%2 != 0 {
				rib = 0.07
			}
			rib += 0.03 * knit(float64(y)*1.7)
			col := scale(cVest, light+rib)
			if 41.2 < z && z < 43.0 {
				if z > 42.1 {
					col = scale(cGreen, light)
				} else {
					col = scale(cSilver, light)
				}
			}
			if math.Abs(th) < vhalf && z > 53 {
				edge := 1 - math.Abs(th)/math.Max(vhalf, 1)
				sh := 0.78 + 0.22*smooth(0.0, 0.5, edge) - 0.12*smooth(62.5, 64.5, z)*(1-edge)
				sh -= 0.06 * math.Max(0, fold(th*0.4+z*0.6))
				col = rgb{236 * sh, 236 * sh, 234 * sh}
				if math.Abs(th) < 6.5 && z < 64.2 { // tie with stripes
					band := int(z*1.6 + th*0.12)
					band = ((band % 3) + 3) % 3
					base := cSilver
					if band != 0 {
						base = cGreen
					}
					col = scale(base, 0.85+0.2*(1-math.Abs(th)/6.5)-0.1*smooth(56, 53, z))
				}
				if 64.2 <= z && math.Abs(th) < 7.5 {
					col = scale(cGreen, 0.8+0.25*(1-math.Abs(th)/7.5)) // knot
				}
			} else if math.Abs(math.Abs(th)-vhalf) < 2.2 && z > 53 {
				if math.Abs(th) > vhalf {
					col = scale(cGreen, light)
				} else {
					col = scale(cSilver, light)
				}
			}
			if z > 64.0 && 7 < math.Abs(th) && math.Abs(th) < 27 { // collar points
				col = rgb{244 * light, 244 * light, 242 * light}
			}
			cv.px[y][x] = col
		}
	}
	for y := 160; y < 256; y++ {
		z := 46.5 - float64(y-160)/95*18
		for x := 0; x < 256; x++ {
			th := rad((float64(x)/256 - 0.5) * 360)
			light := 0.72 + 0.28*math.Max(0, math.Cos(th))
			f := light * (1.0 + 0.22*math.Cos(16*th) - 0.14*smooth(30.5, 28.5, z) - 0.10*smooth(43, 46.5, z))
			cv.px[y][x] = scale(cSkirt, f)
		}
	}
	return cv.save(path)
}
