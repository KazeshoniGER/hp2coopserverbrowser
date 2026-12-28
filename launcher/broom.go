package main

// Characters on the broom (Quidditch). In the game the broom is part of
// every broom model; there is no broom of its own. The launcher takes the
// broom (bones Cylinder01 and BroomTail) out of Harry's broom model and puts
// it under the character's own model. The animations are Harry's broom
// animations on the character's own bone lengths (retargetAnim), so the
// character flies with all of Harry's moves. Everything is made on the
// player's PC from his own game files.

import (
	"encoding/binary"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// The broom's bones in Harry's broom model.
var broomBones = []string{"Cylinder01", "BroomTail"}

// handBones: where the game hangs what the figure catches (the Snitch on
// RightHand). Models without them get Harry's.
var handBones = []string{"RightHand", "LeftHand"}

// broomTex: the texture of the broom in Harry's broom model.
const broomTex = "skharryquidTex4"

// RetargetBroom writes <out>/Models/<name>Quid.psk and <name>QuidAnims.psa
// and returns the number of materials of the character (the broom is the
// material after them).
func RetargetBroom(quidPSK, quidPSA, charPSK, outDir, name string) (mats int, err error) {
	psk, psa, mats, err := retargetBroomData(quidPSK, quidPSA, charPSK)
	if err != nil {
		return 0, err
	}
	models := filepath.Join(outDir, "Models")
	if err := writeFileAll(filepath.Join(models, name+"Quid.psk"), psk); err != nil {
		return 0, err
	}
	if err := writeFileAll(filepath.Join(models, name+"QuidAnims.psa"), psa); err != nil {
		return 0, err
	}
	return mats, nil
}

// withoutDummyRoot: a model whose figure (bip01) hangs under a "lock dummy"
// (Nearly Headless Nick) starts with bip01 instead, in the same place.
func withoutDummyRoot(data []byte, path string) ([]byte, error) {
	s, err := parseSkeleton(data, path)
	if err != nil {
		return nil, err
	}
	if len(s.names) < 2 || !strings.EqualFold(s.names[0], "lock dummy") || !strings.EqualFold(s.names[1], "bip01") {
		return data, nil
	}
	ref, rw := s.ch["REFSKELT"], s.ch["RAWWEIGHTS"]
	if rw.size != 12 {
		return nil, fmt.Errorf("%s: unexpected model layout", filepath.Base(path))
	}
	up := func(b []byte, o int) { // one bone less before this one
		if i := int32(binary.LittleEndian.Uint32(b[o:])); i > 0 {
			binary.LittleEndian.PutUint32(b[o:], uint32(i-1))
		}
	}
	out := append([]byte(nil), data[:ref.off]...)
	binary.LittleEndian.PutUint32(out[ref.off-4:], uint32(ref.count-1))
	bones := append([]byte(nil), data[ref.off+ref.size:ref.off+ref.size*ref.count]...)
	q, p := s.rot[1], s.pos[1]
	for k, v := range []float64{q[0], q[1], q[2], q[3], p[0], p[1], p[2]} {
		putF32(bones, 76+4*k, v)
	}
	for i := 0; i < ref.count-1; i++ {
		up(bones, i*ref.size+72)
	}
	out = append(out, bones...)
	out = append(out, data[ref.off+ref.size*ref.count:]...)
	w := readChunks(out)["RAWWEIGHTS"]
	for i := 0; i < w.count; i++ {
		up(out, w.off+i*w.size+8)
	}
	return out, nil
}

func retargetBroomData(quidPSK, quidPSA, charPSK string) (psk, psa []byte, mats int, err error) {
	defer func() {
		if r := recover(); r != nil {
			if b, ok := r.(boneMissing); ok {
				err = fmt.Errorf("%s: bone %q missing", filepath.Base(charPSK), string(b))
				return
			}
			panic(r)
		}
	}()
	quid, err := loadSkeleton(quidPSK)
	if err != nil {
		return nil, nil, 0, err
	}
	raw, err := os.ReadFile(charPSK)
	if err != nil {
		return nil, nil, 0, err
	}
	raw, err = withoutDummyRoot(uniqueBoneNames(raw), charPSK)
	if err != nil {
		return nil, nil, 0, err
	}
	char, err := parseSkeleton(raw, charPSK)
	if err != nil {
		return nil, nil, 0, err
	}
	if !strings.EqualFold(char.names[0], "bip01") || !strings.EqualFold(quid.names[0], "lock dummy") {
		return nil, nil, 0, fmt.Errorf("%s: unexpected skeleton", filepath.Base(charPSK))
	}
	for _, n := range []string{"ACTRHEAD", "PNTS0000", "VTXW0000", "FACE0000", "MATT0000", "REFSKELT", "RAWWEIGHTS"} {
		if _, ok := char.ch[n]; !ok {
			return nil, nil, 0, fmt.Errorf("%s: no %s", filepath.Base(charPSK), n)
		}
		qc, ok := quid.ch[n]
		if !ok || qc.size != char.ch[n].size {
			return nil, nil, 0, fmt.Errorf("%s: %s differs", filepath.Base(quidPSK), n)
		}
	}
	if char.ch["PNTS0000"].size != 12 || char.ch["VTXW0000"].size < 13 || char.ch["FACE0000"].size < 7 || char.ch["RAWWEIGHTS"].size != 12 {
		return nil, nil, 0, errors.New("unexpected model layout")
	}

	// ---- skeleton: Harry's root, the character, the broom ----
	// The root (lock dummy) carries the whole figure in the broom
	// animations. The character's bip01 hangs under it with the place it
	// had, so the character's points stay where they are.
	ref, qref := char.ch["REFSKELT"], quid.ch["REFSKELT"]
	entry := func(s *skeleton, c pskChunk, i int) []byte {
		e := make([]byte, c.size)
		copy(e, s.data[c.off+i*c.size:c.off+(i+1)*c.size])
		return e
	}
	setParent := func(e []byte, p int) { binary.LittleEndian.PutUint32(e[72:], uint32(int32(p))) }
	n := ref.count
	var bones []byte
	root := entry(quid, qref, 0)
	binary.LittleEndian.PutUint32(root[68:], 2) // bip01 and the broom
	bones = append(bones, root...)
	lq, lp := quid.rot[0], quid.pos[0]
	for i := 0; i < n; i++ {
		e := entry(char, ref, i)
		parent := int(int32(binary.LittleEndian.Uint32(e[72:])))
		if i == 0 {
			// world = root * local: local = root^-1 * world (stored conjugated)
			inv := quat{-lq[0], -lq[1], -lq[2], lq[3]}
			w := qmul(inv, char.rot[0])
			p := qrot(inv, vsub(char.pos[0], lp))
			for k, v := range []float64{-w[0], -w[1], -w[2], w[3], p[0], p[1], p[2]} {
				putF32(e, 76+4*k, v)
			}
			setParent(e, 0)
		} else {
			setParent(e, parent+1)
		}
		bones = append(bones, e...)
	}
	broomIdx := map[int]int{} // bone in Harry's broom model -> new bone
	for k, bn := range broomBones {
		qi := quid.bone(bn)
		e := entry(quid, qref, qi)
		parent := int(int32(binary.LittleEndian.Uint32(e[72:])))
		if k == 0 {
			if parent != 0 {
				return nil, nil, 0, errors.New("broom not under the root")
			}
			setParent(e, 0)
		} else {
			np, ok := broomIdx[parent]
			if !ok {
				return nil, nil, 0, errors.New("broom bones out of order")
			}
			setParent(e, np)
		}
		broomIdx[qi] = n + 1 + k
		bones = append(bones, e...)
	}

	// The hand points the game hangs the Snitch on, where the model has none.
	extra := 0
	for _, hb := range handBones {
		if _, ok := char.has(hb); ok {
			continue
		}
		qi := quid.bone(hb)
		e := entry(quid, qref, qi)
		pn := quid.names[int(int32(binary.LittleEndian.Uint32(e[72:])))]
		cp := char.bone(pn) + 1
		binary.LittleEndian.PutUint32(e[68:], 0)
		setParent(e, cp)
		o := cp*ref.size + 68
		binary.LittleEndian.PutUint32(bones[o:], binary.LittleEndian.Uint32(bones[o:])+1)
		bones = append(bones, e...)
		extra++
	}

	// ---- the broom's points, corners and triangles ----
	qp, qw, qf, qr := quid.ch["PNTS0000"], quid.ch["VTXW0000"], quid.ch["FACE0000"], quid.ch["RAWWEIGHTS"]
	onBroom := map[int]bool{}
	for i := 0; i < qr.count; i++ {
		o := qr.off + i*qr.size
		if f32(quid.data, o) <= 0 {
			continue
		}
		if _, ok := broomIdx[int(int32(binary.LittleEndian.Uint32(quid.data[o+8:])))]; ok {
			onBroom[int(int32(binary.LittleEndian.Uint32(quid.data[o+4:])))] = true
		}
	}
	wedgePoint := func(w int) int {
		return int(binary.LittleEndian.Uint16(quid.data[qw.off+w*qw.size:]))
	}
	cp, cw := char.ch["PNTS0000"], char.ch["VTXW0000"]
	mats = char.ch["MATT0000"].count
	newPoint, newWedge := map[int]int{}, map[int]int{}
	var pts, wedges, faces, weights []byte
	for f := 0; f < qf.count; f++ {
		o := qf.off + f*qf.size
		var w [3]int
		all := true
		for k := 0; k < 3; k++ {
			w[k] = int(binary.LittleEndian.Uint16(quid.data[o+2*k:]))
			all = all && w[k] < qw.count && onBroom[wedgePoint(w[k])]
		}
		if !all {
			continue
		}
		e := make([]byte, qf.size)
		copy(e, quid.data[o:o+qf.size])
		for k := 0; k < 3; k++ {
			nw, ok := newWedge[w[k]]
			if !ok {
				pi := wedgePoint(w[k])
				np, ok := newPoint[pi]
				if !ok {
					np = cp.count + len(newPoint)
					newPoint[pi] = np
					pts = append(pts, quid.data[qp.off+pi*12:qp.off+pi*12+12]...)
				}
				we := make([]byte, qw.size)
				copy(we, quid.data[qw.off+w[k]*qw.size:])
				binary.LittleEndian.PutUint16(we, uint16(np))
				we[12] = byte(mats)
				nw = cw.count + len(newWedge)
				newWedge[w[k]] = nw
				wedges = append(wedges, we...)
			}
			binary.LittleEndian.PutUint16(e[2*k:], uint16(nw))
		}
		e[6] = byte(mats)
		faces = append(faces, e...)
	}
	if len(faces) == 0 || cw.count+len(newWedge) > 65535 {
		return nil, nil, 0, errors.New("no broom found")
	}
	for i := 0; i < qr.count; i++ {
		o := qr.off + i*qr.size
		np, ok := newPoint[int(int32(binary.LittleEndian.Uint32(quid.data[o+4:])))]
		if !ok {
			continue
		}
		nb, ok := broomIdx[int(int32(binary.LittleEndian.Uint32(quid.data[o+8:])))]
		if !ok {
			continue
		}
		e := make([]byte, 12)
		copy(e, quid.data[o:o+4])
		binary.LittleEndian.PutUint32(e[4:], uint32(np))
		binary.LittleEndian.PutUint32(e[8:], uint32(nb))
		weights = append(weights, e...)
	}

	// ---- write the model ----
	for _, cn := range []string{"ACTRHEAD", "PNTS0000", "VTXW0000", "FACE0000", "MATT0000", "REFSKELT", "RAWWEIGHTS"} {
		c := char.ch[cn]
		body := append([]byte(nil), char.data[c.off:c.off+c.size*c.count]...)
		count := c.count
		switch cn {
		case "PNTS0000":
			body, count = append(body, pts...), count+len(newPoint)
		case "VTXW0000":
			body, count = append(body, wedges...), count+len(newWedge)
		case "FACE0000":
			body, count = withoutProps(char, body, c.size)
			body, count = append(body, faces...), count+len(faces)/c.size
		case "MATT0000":
			m := make([]byte, c.size)
			copy(m, char.data[c.off:c.off+c.size])
			copy(m[:64], make([]byte, 64))
			copy(m, "CoopBroom")
			binary.LittleEndian.PutUint32(m[64:], uint32(mats)) // texture slot
			body, count = append(body, m...), count+1
		case "REFSKELT":
			body, count = bones, n+1+len(broomBones)+extra
		case "RAWWEIGHTS":
			for i := 0; i < c.count; i++ { // bones moved down by the new root
				o := i*12 + 8
				binary.LittleEndian.PutUint32(body[o:], binary.LittleEndian.Uint32(body[o:])+1)
			}
			body, count = append(body, weights...), count+len(weights)/12
		}
		psk = append(psk, chunkHeader(cn, c.flags, c.size, count)...)
		psk = append(psk, body...)
	}

	// ---- animations: Harry's broom moves on the character's lengths ----
	// The root, bip01 (where the figure sits) and the broom move exactly
	// as Harry's.
	keep := map[string]bool{"lock dummy": true, "bip01": true}
	for _, b := range broomBones {
		keep[strings.ToLower(b)] = true
	}
	psa, err = retargetAnim(quid, quidPSA, char, filepath.Base(charPSK), 1, 1, keep)
	if err != nil {
		return nil, nil, 0, err
	}
	return psk, psa, mats, nil
}

// retargetBroomUC: the import lines of a character's broom model. Its
// textures <skin>Tex<n> are already imported, the broom has its own.
func retargetBroomUC(name, skin string, tex []int, mats int) string {
	var b strings.Builder
	fmt.Fprintf(&b, "#exec MESH MODELIMPORT MESH=%sQuidMesh MODELFILE=Models\\%sQuid.psk LODSTYLE=10\n", name, name)
	fmt.Fprintf(&b, "#exec ANIM IMPORT ANIM=%sQuidAnims ANIMFILE=Models\\%sQuidAnims.psa COMPRESS=1 MAXKEYS=999999 IMPORTSEQS=1\n", name, name)
	fmt.Fprintf(&b, "#exec ANIM DIGEST ANIM=%sQuidAnims VERBOSE\n", name)
	fmt.Fprintf(&b, "#exec MESH DEFAULTANIM MESH=%sQuidMesh ANIM=%sQuidAnims\n", name, name)
	for _, i := range tex {
		fmt.Fprintf(&b, "#exec MESHMAP SETTEXTURE MESHMAP=%sQuidMesh NUM=%d TEXTURE=%sTex%d\n", name, i, skin, i)
	}
	fmt.Fprintf(&b, "#exec MESHMAP SETTEXTURE MESHMAP=%sQuidMesh NUM=%d TEXTURE=CoopBroomTex\n", name, mats)
	return b.String()
}
