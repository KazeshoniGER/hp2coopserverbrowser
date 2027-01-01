package main

// The Pink Lady's back. In the game she only hangs in her picture frame, so
// her model has none: one hole from the neck down to the hem. As a player she
// is seen from behind, so the launcher closes the hole in the exported copy of
// her model, on the player's PC and from his own game files: new rows of
// points between the two edges of the hole, bulging backwards, and a texture
// painted from the sides of her own dress. The preview, her walking model and
// her broom model are all made from that copy; the game's model stays.

import (
	"encoding/binary"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"strings"
)

const (
	ladyMesh     = "skpinkladyMesh"
	ladyDressMat = 1  // the material of her dress
	ladyCols     = 12 // columns of the new back
	ladyRim      = 0.03
)

// ladyDepth: how far (x) the back stands out behind the edges of the hole at
// height z (from the top down, like all keyframes).
var ladyDepth = [][]float64{{78, 0}, {74, 2.4}, {63, 3.2}, {52.7, 6}, {46, 7.5}, {37, 8.5}, {26.6, 9}, {12.5, 9.5}, {0, 9}}

// completeModels closes the Pink Lady's back in the exported models. Models
// that are already complete stay as they are.
func completeModels(dir string) error {
	psk := filepath.Join(dir, "mesh", ladyMesh+".psk")
	tex := func(i int) string {
		return filepath.Join(dir, "Skins", fmt.Sprintf("%sTex%d.bmp", strings.TrimSuffix(ladyMesh, "Mesh"), i))
	}
	data, err := os.ReadFile(psk)
	if err != nil {
		return err
	}
	out, edge, err := ladyWithBack(data)
	if err != nil || out == nil {
		return err
	}
	if err := paintLadyBack(tex(ladyDressMat), tex(readChunks(data)["MATT0000"].count), edge); err != nil {
		return err
	}
	return writeFileAll(psk, out)
}

// ladyRow: the two edges of the hole at one height.
type ladyRow struct {
	point [2]int // left (y < 0) and right edge
	uv    [2]uv
}

// ladyWithBack returns the model with a back, and the rows of the hole for
// the texture; nil when there is no such hole.
func ladyWithBack(data []byte) ([]byte, []ladyRow, error) {
	ch := readChunks(data)
	pt, wd, fc, mt, rw := ch["PNTS0000"], ch["VTXW0000"], ch["FACE0000"], ch["MATT0000"], ch["RAWWEIGHTS"]
	if pt.size != 12 || wd.size != 16 || fc.size != 12 || mt.size != 88 || rw.size != 12 {
		return nil, nil, fmt.Errorf("%s: unexpected model layout", ladyMesh)
	}
	if mt.count != 3 {
		return nil, nil, nil // done before
	}
	le := binary.LittleEndian
	pos := func(p int) v3 { o := pt.off + p*pt.size; return v3{f32(data, o), f32(data, o+4), f32(data, o+8)} }

	// ---- the hole: the edges only one triangle has ----
	type spot [3]int
	type corner struct {
		p  int
		uv uv
	}
	at := map[spot]corner{}
	type edge [2]spot
	used := map[edge]int{}
	for i := 0; i < fc.count; i++ {
		o := fc.off + i*fc.size
		var s [3]spot
		for k := range s {
			w := int(le.Uint16(data[o+2*k:]))
			if w >= wd.count {
				return nil, nil, fmt.Errorf("%s: bad triangle", ladyMesh)
			}
			wo := wd.off + w*wd.size
			p := int(le.Uint16(data[wo:]))
			if p >= pt.count {
				return nil, nil, fmt.Errorf("%s: bad corner", ladyMesh)
			}
			for j, v := range pos(p) {
				s[k][j] = int(math.Round(v * 100))
			}
			if data[o+6] == ladyDressMat {
				at[s[k]] = corner{p, uv{f32(data, wo+4), f32(data, wo+8)}}
			}
		}
		for k := range s {
			a, b := s[k], s[(k+1)%3]
			if used[edge{b, a}] > 0 {
				used[edge{b, a}]++
			} else {
				used[edge{a, b}]++
			}
		}
	}
	next := map[spot][]spot{}
	for e, n := range used {
		if n == 1 {
			next[e[0]] = append(next[e[0]], e[1])
			next[e[1]] = append(next[e[1]], e[0])
		}
	}
	noHole := fmt.Errorf("%s: the open back was not found as expected", ladyMesh)
	var top spot
	first := true
	for s, n := range next {
		if _, dress := at[s]; !dress || len(n) != 2 {
			return nil, nil, noHole
		}
		if first || s[2] > top[2] {
			top, first = s, false
		}
	}
	if first {
		return nil, nil, noHole
	}
	// From the neck down both sides to the hem.
	var side [2][]spot
	for k := range side {
		prev, cur := top, next[top][k]
		for cur != top && len(side[k]) < 50 {
			side[k] = append(side[k], cur)
			if cur[2] < 50 { // the hem
				break
			}
			n := next[cur][0]
			if n == prev {
				n = next[cur][1]
			}
			prev, cur = cur, n
		}
	}
	if len(side[0]) != len(side[1]) || len(side[0]) < 3 {
		return nil, nil, noHole
	}
	if side[0][len(side[0])-1][1] > 0 {
		side[0], side[1] = side[1], side[0]
	}
	var rows []ladyRow
	for i := range side[0] {
		l, r := side[0][i], side[1][i]
		if l[1] >= 0 || r[1] <= 0 || math.Abs(float64(l[2]-r[2])) > 300 {
			return nil, nil, noHole
		}
		rows = append(rows, ladyRow{[2]int{at[l].p, at[r].p}, [2]uv{at[l].uv, at[r].uv}})
	}

	// ---- the new part ----
	s, err := parseSkeleton(uniqueBoneNames(data), ladyMesh)
	if err != nil {
		return nil, nil, err
	}
	weights := map[int][]boneW{}
	for i := 0; i < rw.count; i++ {
		o := rw.off + i*rw.size
		p, b := int(le.Uint32(data[o+4:])), int(le.Uint32(data[o+8:]))
		if b >= len(s.names) {
			return nil, nil, fmt.Errorf("%s: bad weight", ladyMesh)
		}
		weights[p] = append(weights[p], boneW{b, f32(data, o)})
	}
	// Our mesh type numbers from 0: the first points stand for the old ones.
	m := &mesh{skel: s}
	for i := 0; i < pt.count; i++ {
		m.points = append(m.points, pos(i))
		m.weights = append(m.weights, nil)
	}
	back := func(c v3) *v3 { return &v3{-1, 0, 0} }
	mat := mt.count
	P, UV := make([][]int, len(rows)), make([][]uv, len(rows))
	for i, r := range rows {
		a, b := m.points[r.point[0]], m.points[r.point[1]]
		for c := 0; c <= ladyCols; c++ {
			t := float64(c) / ladyCols
			UV[i] = append(UV[i], uv{ladyRim + (1-2*ladyRim)*t, lerp(r.uv[0].v, r.uv[1].v, t)})
			if c == 0 || c == ladyCols {
				P[i] = append(P[i], r.point[c/ladyCols])
				continue
			}
			p := lerp3(a, b, t)
			p[0] -= keyframes(ladyDepth, p[2])[0] * (1 - math.Pow(math.Abs(2*t-1), 2.5))
			var ws []bw
			for k, side := range r.point {
				share := smooth(0, 1, t)
				if k == 0 {
					share = 1 - share
				}
				for _, w := range weights[side] {
					f := share * w.w
					if n := strings.ToLower(s.names[w.idx]); strings.Contains(n, "arm") || strings.Contains(n, "clavicle") {
						f *= sq(2*t - 1) // the arms move the back only near them
					}
					ws = append(ws, bw{idx: w.idx, w: f})
				}
			}
			P[i] = append(P[i], m.point(p, ws))
		}
	}
	m.grid(P, UV, mat, back, false, 0)
	apex := at[top]
	for c := 0; c < ladyCols; c++ {
		m.tri(m.wedge(apex.p, 0.5, UV[0][0].v-0.04, mat),
			m.wedge(P[0][c], UV[0][c].u, UV[0][c].v, mat),
			m.wedge(P[0][c+1], UV[0][c+1].u, UV[0][c+1].v, mat), mat, back(v3{}), 0)
	}

	// ---- old model + new part ----
	putF := func(b []byte, v float64) []byte { return le.AppendUint32(b, math.Float32bits(float32(v))) }
	var np, nw, nf, nr []byte
	for i := pt.count; i < len(m.points); i++ {
		for _, v := range m.points[i] {
			np = putF(np, v)
		}
		for _, w := range m.weights[i] {
			nr = putF(nr, w.w)
			nr = le.AppendUint32(nr, uint32(i))
			nr = le.AppendUint32(nr, uint32(w.idx))
		}
	}
	for _, w := range m.wedges {
		nw = le.AppendUint32(nw, uint32(w.p))
		nw = putF(putF(nw, w.u), w.v)
		nw = append(nw, byte(w.mat), 0, 0, 0)
	}
	for _, f := range m.faces {
		for _, w := range []int{f.a, f.b, f.c} {
			nf = le.AppendUint16(nf, uint16(wd.count+w))
		}
		nf = append(nf, byte(f.mat), 0, 0, 0, 0, 0)
	}
	nm := append([]byte(nil), data[mt.off+ladyDressMat*mt.size:mt.off+(ladyDressMat+1)*mt.size]...)
	copy(nm, make([]byte, 64))
	copy(nm, fmt.Sprintf("%sTex%d", strings.TrimSuffix(ladyMesh, "Mesh"), mat))
	le.PutUint32(nm[64:], uint32(mat))
	var out []byte
	for _, n := range []string{"ACTRHEAD", "PNTS0000", "VTXW0000", "FACE0000", "MATT0000", "REFSKELT", "RAWWEIGHTS"} {
		c, ok := ch[n]
		if !ok {
			return nil, nil, fmt.Errorf("%s: no %s", ladyMesh, n)
		}
		body := append([]byte(nil), data[c.off:c.off+c.size*c.count]...)
		body = append(body, map[string][]byte{"PNTS0000": np, "VTXW0000": nw, "FACE0000": nf, "MATT0000": nm, "RAWWEIGHTS": nr}[n]...)
		count := 0
		if c.size > 0 {
			count = len(body) / c.size
		}
		out = append(out, chunkHeader(n, c.flags, c.size, count)...)
		out = append(out, body...)
	}
	return out, rows, nil
}

// paintLadyBack paints the back of the dress from the sides of the player's
// own texture: the drapes that run down there from the waist go on over the
// back and meet in the middle. A narrow strip at the edges of the hole carries
// on exactly what lies beside it, so no seam shows.
func paintLadyBack(dress, path string, rows []ladyRow) error {
	src, err := readBMP(dress)
	if err != nil {
		return err
	}
	// one pixel between the four around it
	pick := func(u, v float64) rgb {
		x, y := clampf(u*float64(src.w)-0.5, 0, float64(src.w)-1.001), clampf(v*float64(src.h)-0.5, 0, float64(src.h)-1.001)
		x0, y0 := int(x), int(y)
		var c rgb
		for k := range c {
			c[k] = lerp(lerp(src.px[y0][x0][k], src.px[y0][x0+1][k], x-float64(x0)),
				lerp(src.px[y0+1][x0][k], src.px[y0+1][x0+1][k], x-float64(x0)), y-float64(y0))
		}
		return c
	}
	var keys [2][][]float64
	for i := len(rows) - 1; i >= 0; i-- { // the largest v first
		for k := range keys {
			keys[k] = append(keys[k], []float64{rows[i].uv[k].v, rows[i].uv[k].u})
		}
	}
	const edge = 0.09 // width (t) of the strips at the edges
	waist := rows[1]
	cv := newCanvas(256, 256, rgb{})
	for y := 0; y < cv.h; y++ {
		v := (float64(y) + 0.5) / float64(cv.h)
		if v0 := rows[0].uv[0].v; v < v0 {
			v = 2*v0 - v // above the first row: the bodice, not the shawl
		}
		ul, ur := keyframes(keys[0], v)[0], keyframes(keys[1], v)[0]
		dl, dr := ul, ur // where the drapes come from
		if v > waist.uv[0].v {
			dl, dr = waist.uv[0].u, waist.uv[1].u
		}
		// How much of the dress each half shows: on the bodice less, the
		// shawl's ends hang beside it.
		reach := lerp(0.20, 0.30, smooth(waist.uv[0].v-0.02, waist.uv[0].v+0.08, v))
		for x := 0; x < cv.w; x++ {
			t := clamp01(((float64(x)+0.5)/float64(cv.w) - ladyRim) / (1 - 2*ladyRim))
			l := pick(dl+reach*t, v)
			r := pick(dr-reach*(1-t), v)
			own, k := pick(ul+reach*t, v), 1-smooth(0, edge, t)
			if t > 0.5 {
				own, k = pick(ur-reach*(1-t), v), 1-smooth(0, edge, 1-t)
			}
			mid := smooth(0.40, 0.60, t)
			for i := range l {
				cv.px[y][x][i] = lerp(lerp(l[i], r[i], mid), own[i], k)
			}
		}
	}
	return cv.save(path)
}
