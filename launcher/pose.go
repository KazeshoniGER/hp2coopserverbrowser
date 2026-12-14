package main

// Posed previews: the launcher's 3D preview shows each character the way
// it stands in the game, in the first frame of its idle animation, with a
// wand in the right hand. The model is moved like in the game (retarget.go
// for characters with their own skeleton, Harry's animations unchanged for
// models that already have Harry's skeleton) and saved as a small .psk the
// viewer reads like the others. Made on the player's PC from his own game
// files, cached next to the exported models.

import (
	"encoding/binary"
	"errors"
	"fmt"
	"log"
	"math"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

var poseMu sync.Mutex

const poseSeq = "idle"

// poseVersion is part of the cached file names: raise it whenever the
// pose code changes, so no launcher shows an old cached pose.
const poseVersion = 10
const wandMat = "CoopWand" // the viewer draws this material wand-coloured

// posedMesh returns the name under /preview/posed/ of the posed model of
// mesh with a wand of the given size (made on first use), or "" when it
// cannot be made.
func posedMesh(mesh string, wand float64) string {
	if !texNameRE.MatchString(mesh) {
		return ""
	}
	poseMu.Lock()
	defer poseMu.Unlock()
	src := filepath.Join(previewDir(), "mesh", mesh+".psk")
	psa := filepath.Join(previewDir(), "anim", "skHarryAnims.psa")
	name := fmt.Sprintf("%s_p%d", mesh, poseVersion)
	if wand != 1 {
		name += fmt.Sprintf("_w%02.0f", wand*10)
	}
	dst := filepath.Join(previewDir(), "posed", name+".psk")
	si, err1 := os.Stat(src)
	ai, err2 := os.Stat(psa)
	if err1 != nil || err2 != nil {
		return ""
	}
	if di, err := os.Stat(dst); err == nil && di.ModTime().After(si.ModTime()) && di.ModTime().After(ai.ModTime()) {
		return name
	}
	b, err := makePosed(src, psa, wand)
	if err != nil {
		log.Printf("preview pose %s: %v", mesh, err)
		return ""
	}
	if err := writeFileAll(dst, b); err != nil {
		return ""
	}
	return name
}

func makePosed(meshPSK, harryPSA string, wand float64) ([]byte, error) {
	raw, err := os.ReadFile(meshPSK)
	if err != nil {
		return nil, err
	}
	psk := uniqueBoneNames(raw)
	s, err := parseSkeleton(psk, meshPSK)
	if err != nil {
		return nil, err
	}
	var anim []byte
	if _, ok := s.has("WeaponRight"); ok {
		// Harry, Draconia, Goyle: Harry's animations as they are.
		if anim, err = os.ReadFile(harryPSA); err != nil {
			return nil, err
		}
	} else {
		harryPSK := filepath.Join(filepath.Dir(meshPSK), "skHarryMesh.psk")
		if psk, anim, _, err = retargetData(harryPSK, harryPSA, meshPSK); err != nil {
			return nil, err
		}
	}
	return posePSK(psk, anim, meshPSK, wand)
}

// faceBone: the mouth stays as the model was made (closed); Harry's
// animations open other faces' mouths wide. Eyes and brows keep animating
// (in the models' rest pose the eyes are shut).
func faceBone(name string) bool {
	n := strings.ToLower(name)
	for _, p := range []string{"face_root", "mouth", "jaw", "leftcorner", "rtcorner", "upperlip"} {
		if strings.HasPrefix(n, p) {
			return true
		}
	}
	return false
}

type bonePose struct {
	q quat
	p v3
}

// posePSK moves the model into the first frame of its idle animation and
// adds a wand at the WeaponRight bone.
func posePSK(psk, anim []byte, name string, wand float64) (out []byte, err error) {
	defer func() {
		if r := recover(); r != nil {
			if b, ok := r.(boneMissing); ok {
				err = fmt.Errorf("bone %q missing", string(b))
				return
			}
			panic(r)
		}
	}()
	s, err := parseSkeleton(psk, name)
	if err != nil {
		return nil, err
	}
	ref := s.ch["REFSKELT"]
	n := ref.count
	local := make([]bonePose, n)
	parent := make([]int, n)
	for i := 0; i < n; i++ {
		p := ref.off + i*ref.size
		parent[i] = int(int32(binary.LittleEndian.Uint32(s.data[p+72:])))
		local[i] = bonePose{
			quat{f32(s.data, p+76), f32(s.data, p+80), f32(s.data, p+84), f32(s.data, p+88)},
			v3{f32(s.data, p+92), f32(s.data, p+96), f32(s.data, p+100)},
		}
	}

	// The idle frame from the animation set, by bone name.
	ach := readChunks(anim)
	bn, info, keys := ach["BONENAMES"], ach["ANIMINFO"], ach["ANIMKEYS"]
	if bn.size != 120 || info.size != 168 || keys.size != 32 || bn.count == 0 {
		return nil, errors.New("unexpected animation layout")
	}
	first := -1
	for i := 0; i < info.count; i++ {
		p := info.off + i*info.size
		seq := string(anim[p : p+64])
		if k := strings.IndexByte(seq, 0); k >= 0 {
			seq = seq[:k]
		}
		if strings.EqualFold(seq, poseSeq) {
			first = int(int32(binary.LittleEndian.Uint32(anim[p+160:])))
			break
		}
	}
	if first < 0 || (first+1)*bn.count > keys.count {
		return nil, errors.New("no idle animation")
	}
	for b := 0; b < bn.count; b++ {
		p := bn.off + b*bn.size
		bname := string(anim[p : p+64])
		if k := strings.IndexByte(bname, 0); k >= 0 {
			bname = bname[:k]
		}
		bname = strings.TrimSpace(bname)
		i, ok := s.has(bname)
		if !ok || faceBone(bname) {
			continue
		}
		o := keys.off + (first*bn.count+b)*keys.size
		local[i] = bonePose{
			quat{f32(anim, o+12), f32(anim, o+16), f32(anim, o+20), f32(anim, o+24)},
			v3{f32(anim, o), f32(anim, o+4), f32(anim, o+8)},
		}
	}
	// World poses, the same way parseSkeleton builds the bind pose.
	world := make([]bonePose, n)
	for i := 0; i < n; i++ {
		l := local[i]
		if i == 0 || parent[i] < 0 || parent[i] >= i {
			world[i] = l
			continue
		}
		pw := world[parent[i]]
		qc := quat{-l.q[0], -l.q[1], -l.q[2], l.q[3]}
		world[i] = bonePose{qmul(pw.q, qc), vadd(pw.p, qrot(pw.q, l.p))}
	}

	// Skin the points: bind pose -> bone space -> posed bone.
	po, wc, fc, mc, rc := s.ch["PNTS0000"], s.ch["VTXW0000"], s.ch["FACE0000"], s.ch["MATT0000"], s.ch["RAWWEIGHTS"]
	if po.count == 0 || wc.size != 16 || fc.size != 12 || mc.size != 88 || rc.size != 12 {
		return nil, errors.New("unexpected model layout")
	}
	pts := make([]v3, po.count)
	sum := make([]float64, po.count)
	for i := 0; i < rc.count; i++ {
		o := rc.off + i*rc.size
		w := f32(s.data, o)
		pi := int(int32(binary.LittleEndian.Uint32(s.data[o+4:])))
		b := int(int32(binary.LittleEndian.Uint32(s.data[o+8:])))
		if pi < 0 || pi >= po.count || b < 0 || b >= n || w <= 0 {
			continue
		}
		q := po.off + pi*12
		p := v3{f32(s.data, q), f32(s.data, q+4), f32(s.data, q+8)}
		bq := s.rot[b]
		inBone := qrot(quat{-bq[0], -bq[1], -bq[2], bq[3]}, vsub(p, s.pos[b]))
		pts[pi] = vadd(pts[pi], vmul(vadd(world[b].p, qrot(world[b].q, inBone)), w))
		sum[pi] += w
	}
	for i := range pts {
		if sum[i] > 0 {
			pts[i] = vmul(pts[i], 1/sum[i])
		} else {
			q := po.off + i*12
			pts[i] = v3{f32(s.data, q), f32(s.data, q+4), f32(s.data, q+8)}
		}
	}

	wedges := append([]byte(nil), s.data[wc.off:wc.off+wc.size*wc.count]...)
	faces := append([]byte(nil), s.data[fc.off:fc.off+fc.size*fc.count]...)
	mats := append([]byte(nil), s.data[mc.off:mc.off+mc.size*mc.count]...)
	nMats := mc.count

	// The wand: a thin tapered stick along the WeaponRight bone, out of the
	// front of the fist (the bone's -Z axis), as the engine holds it.
	if wb, ok := s.has("WeaponRight"); ok {
		dir := vnorm(qrot(world[wb].q, v3{0, 0, -1}))
		start := vsub(world[wb].p, vmul(dir, 2.0*wand))
		length := 14.0 * wand
		const sides = 6
		_, a, c := ringBasis(dir)
		base := len(pts)
		for r, rad := range []float64{0.32 * wand, 0.16 * wand} {
			cen := vadd(start, vmul(dir, length*float64(r)))
			for k := 0; k < sides; k++ {
				th := 2 * math.Pi * float64(k) / sides
				pts = append(pts, vadd(cen, vadd(vmul(a, rad*math.Cos(th)), vmul(c, rad*math.Sin(th)))))
			}
		}
		pts = append(pts, vsub(start, vmul(dir, 0.1)), vadd(start, vmul(dir, length+0.3)))
		if len(pts) > 65535 || wc.count+len(pts)-base > 65535 {
			return nil, errors.New("model too large")
		}
		w0 := wc.count
		for i := base; i < len(pts); i++ {
			e := make([]byte, 16)
			binary.LittleEndian.PutUint16(e, uint16(i))
			e[12] = byte(nMats)
			wedges = append(wedges, e...)
		}
		tri := func(x, y, z int) {
			e := make([]byte, 12)
			binary.LittleEndian.PutUint16(e, uint16(w0+x))
			binary.LittleEndian.PutUint16(e[2:], uint16(w0+y))
			binary.LittleEndian.PutUint16(e[4:], uint16(w0+z))
			e[6] = byte(nMats)
			faces = append(faces, e...)
		}
		for k := 0; k < sides; k++ {
			k2 := (k + 1) % sides
			tri(k, k2, sides+k2)
			tri(k, sides+k2, sides+k)
			tri(2*sides, k2, k)               // grip end
			tri(2*sides+1, sides+k, sides+k2) // tip
		}
		m := make([]byte, 88)
		copy(m, wandMat)
		binary.LittleEndian.PutUint32(m[64:], uint32(nMats))
		mats = append(mats, m...)
		nMats++
	}

	var buf []byte
	chunk := func(name string, size, count int, body []byte) {
		buf = append(buf, chunkHeader(name, 1999801, size, count)...)
		buf = append(buf, body...)
	}
	p := make([]byte, 0, len(pts)*12)
	for _, x := range pts {
		for k := 0; k < 3; k++ {
			p = binary.LittleEndian.AppendUint32(p, math.Float32bits(float32(x[k])))
		}
	}
	chunk("ACTRHEAD", 0, 0, nil)
	chunk("PNTS0000", 12, len(pts), p)
	chunk("VTXW0000", 16, len(wedges)/16, wedges)
	chunk("FACE0000", 12, len(faces)/12, faces)
	chunk("MATT0000", 88, nMats, mats)
	return buf, nil
}
