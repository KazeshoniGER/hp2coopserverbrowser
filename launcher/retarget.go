package main

// Retargeting: a character gets its own copy of its model with Harry's wand
// bones added, and its own animation set made from Harry's animations, with
// Harry's bone rotations but the character's own bone lengths. Without it
// the character is moved with Harry's bone lengths (sunken eyes, the wand
// off the hand on long arms) and the engine cannot draw the wand.
// Everything is made on the player's PC from his own game files.

import (
	"encoding/binary"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"strings"
)

// retargetName: skhermioneMesh -> skCoophermione (Mesh / Anims / Tex<n>).
func retargetName(mesh string) string {
	return "skCoop" + strings.TrimSuffix(strings.TrimPrefix(mesh, "sk"), "Mesh")
}

func putF32(b []byte, o int, v float64) {
	binary.LittleEndian.PutUint32(b[o:], math.Float32bits(float32(v)))
}

func vlen(a v3) float64 { return math.Sqrt(vdot(a, a)) }

// Local reference position of bone i (relative to its parent).
func (s *skeleton) local(i int) v3 {
	p := s.ch["REFSKELT"].off + i*s.ch["REFSKELT"].size
	return v3{f32(s.data, p+92), f32(s.data, p+96), f32(s.data, p+100)}
}

func (s *skeleton) has(name string) (int, bool) {
	i, ok := s.index[strings.ToLower(name)]
	return i, ok
}

// Retarget writes <out>/Models/<name>.psk and <name>Anims.psa and returns
// the number of materials of the model.
func Retarget(harryPSK, harryPSA, charPSK, outDir, name string) (mats int, err error) {
	psk, psa, mats, err := retargetData(harryPSK, harryPSA, charPSK)
	if err != nil {
		return 0, err
	}
	models := filepath.Join(outDir, "Models")
	if err := writeFileAll(filepath.Join(models, name+".psk"), psk); err != nil {
		return 0, err
	}
	if err := writeFileAll(filepath.Join(models, name+"Anims.psa"), psa); err != nil {
		return 0, err
	}
	return mats, nil
}

// retargetData makes the model and the animation set of Retarget in memory.
func retargetData(harryPSK, harryPSA, charPSK string) (psk, psa []byte, mats int, err error) {
	defer func() {
		if r := recover(); r != nil {
			if b, ok := r.(boneMissing); ok {
				err = fmt.Errorf("%s: bone %q missing", filepath.Base(charPSK), string(b))
				return
			}
			panic(r)
		}
	}()
	harry, err := loadSkeleton(harryPSK)
	if err != nil {
		return nil, nil, 0, err
	}
	raw, err := os.ReadFile(charPSK)
	if err != nil {
		return nil, nil, 0, err
	}
	char, err := parseSkeleton(uniqueBoneNames(raw), charPSK)
	if err != nil {
		return nil, nil, 0, err
	}
	if _, ok := char.has("WeaponRight"); ok {
		return nil, nil, 0, fmt.Errorf("%s already has wand bones", filepath.Base(charPSK))
	}
	// Leg length moves the whole body (root bone); forearm length the wand.
	legH := harry.at("bip01 Pelvis")[2] - harry.at("bip01 R Foot")[2]
	legC := char.at("bip01 Pelvis")[2] - char.at("bip01 R Foot")[2]
	armH := vlen(harry.local(harry.bone("bip01 R Hand")))
	armC := vlen(char.local(char.bone("bip01 R Hand")))
	if legH <= 1 || legC <= 1 || armH <= 0.1 || armC <= 0.1 {
		return nil, nil, 0, fmt.Errorf("%s: odd proportions", filepath.Base(charPSK))
	}
	legRatio, armRatio := legC/legH, armC/armH

	// ---- model: the character's own, plus Harry's two wand bones ----
	add := []string{"WeaponRight", "WeaponLeft"}
	ref := char.ch["REFSKELT"]
	bones := make([]byte, ref.size*ref.count, ref.size*(ref.count+len(add)))
	copy(bones, char.data[ref.off:ref.off+ref.size*ref.count])
	hRef := harry.ch["REFSKELT"]
	for _, n := range add {
		hi := harry.bone(n)
		e := make([]byte, ref.size)
		copy(e, harry.data[hRef.off+hi*hRef.size:hRef.off+(hi+1)*hRef.size])
		hParent := int(int32(binary.LittleEndian.Uint32(e[72:])))
		parent := char.bone(harry.names[hParent])
		binary.LittleEndian.PutUint32(e[68:], 0)              // no children
		binary.LittleEndian.PutUint32(e[72:], uint32(parent)) // parent in this model
		for k := 0; k < 3; k++ {
			putF32(e, 92+4*k, f32(e, 92+4*k)*armRatio)
		}
		pc := parent * ref.size
		binary.LittleEndian.PutUint32(bones[pc+68:], binary.LittleEndian.Uint32(bones[pc+68:])+1)
		bones = append(bones, e...)
	}
	for _, n := range []string{"ACTRHEAD", "PNTS0000", "VTXW0000", "FACE0000", "MATT0000", "REFSKELT", "RAWWEIGHTS"} {
		c, ok := char.ch[n]
		if !ok {
			return nil, nil, 0, fmt.Errorf("%s: no %s", filepath.Base(charPSK), n)
		}
		body := char.data[c.off : c.off+c.size*c.count]
		count := c.count
		if n == "REFSKELT" {
			body, count = bones, c.count+len(add)
		}
		if n == "FACE0000" {
			body, count = withoutProps(char, body, c.size)
		}
		psk = append(psk, chunkHeader(n, c.flags, c.size, count)...)
		psk = append(psk, body...)
	}
	mats = char.ch["MATT0000"].count

	// ---- animations: Harry's rotations, the character's lengths ----
	out, err := retargetAnim(harry, harryPSA, char, filepath.Base(charPSK), legRatio, armRatio, nil)
	if err != nil {
		return nil, nil, 0, err
	}
	return psk, out, mats, nil
}

// retargetAnim makes an animation set for the character from one of
// Harry's: his rotations on the character's own bone lengths. The root bone
// is scaled by legRatio, the wand bones by armRatio; bones named in keep
// (lower case) move exactly as Harry's.
func retargetAnim(harry *skeleton, harryPSA string, char *skeleton, charFile string, legRatio, armRatio float64, keep map[string]bool) ([]byte, error) {
	ref := char.ch["REFSKELT"]
	anim, err := os.ReadFile(harryPSA)
	if err != nil {
		return nil, err
	}
	ach := readChunks(anim)
	bn, keys := ach["BONENAMES"], ach["ANIMKEYS"]
	if bn.size != 120 || keys.size != 32 || bn.count == 0 || keys.count%bn.count != 0 {
		return nil, fmt.Errorf("%s: unexpected layout", filepath.Base(harryPSA))
	}
	type fix struct {
		mode     int // 0 keep, 1 own length, 2 scale, 3 own rest pose (face)
		own      v3
		harryRef v3
		scale    float64
		ownQ     quat
	}
	meshName := strings.TrimSuffix(charFile, ".psk")
	var idle map[string]bonePose
	if ownHead(meshName) {
		own := filepath.Join(filepath.Dir(harryPSA), strings.TrimSuffix(meshName, "Mesh")+"Anims.psa")
		if idle, err = idlePose(own); err != nil {
			return nil, err
		}
	}
	fixes := make([]fix, bn.count)
	for b := 0; b < bn.count; b++ {
		p := bn.off + b*bn.size
		n := string(anim[p : p+64])
		if k := strings.IndexByte(n, 0); k >= 0 {
			n = n[:k]
		}
		hr := v3{f32(anim, p+92), f32(anim, p+96), f32(anim, p+100)}
		switch ln := strings.ToLower(n); {
		case keep[ln]:
			// moves as Harry's
		case b == 0:
			fixes[b] = fix{mode: 2, scale: legRatio}
		case ln == "weaponright" || ln == "weaponleft":
			fixes[b] = fix{mode: 2, scale: armRatio}
		case idle != nil && headBone(ln) && idle[ln] != (bonePose{}):
			// the character's own idle pose (OwnHead)
			fixes[b] = fix{mode: 3, own: idle[ln].p, ownQ: idle[ln].q}
		case faceBone(n) || turnedFace(harry, char, n):
			// Harry's mouth movements open other faces wide:
			// the mouth stays as the model was made (closed).
			if ci, ok := char.has(n); ok {
				rp := ref.off + ci*ref.size
				q := quat{f32(char.data, rp+76), f32(char.data, rp+80), f32(char.data, rp+84), f32(char.data, rp+88)}
				fixes[b] = fix{mode: 3, own: char.local(ci), ownQ: q}
			}
		default:
			if ci, ok := char.has(n); ok {
				fixes[b] = fix{mode: 1, own: char.local(ci), harryRef: hr}
			}
		}
	}
	out := make([]byte, len(anim))
	copy(out, anim)
	for k := 0; k < keys.count; k++ {
		f := fixes[k%bn.count]
		o := keys.off + k*keys.size
		if f.mode == 0 {
			continue
		}
		pos := v3{f32(out, o), f32(out, o+4), f32(out, o+8)}
		if f.mode == 3 {
			for i := 0; i < 3; i++ {
				putF32(out, o+4*i, f.own[i])
			}
			for i := 0; i < 4; i++ {
				putF32(out, o+12+4*i, f.ownQ[i])
			}
			continue
		}
		if f.mode == 1 {
			// A bone the animation only turns gets the character's own
			// length; one it also moves keeps the motion, scaled.
			if vlen(vsub(pos, f.harryRef)) < 0.05 {
				pos = f.own
			} else if hl := vlen(f.harryRef); hl > 0.01 {
				pos = vmul(pos, vlen(f.own)/hl)
			}
		} else {
			pos = vmul(pos, f.scale)
		}
		for i := 0; i < 3; i++ {
			putF32(out, o+4*i, pos[i])
		}
	}
	return out, nil
}

// uniqueBoneNames: some models (Snape, Lucius, Lockhart) name the end
// point of a chain like the bone itself (two "bip01 Head"). Animations find
// bones by name, so the later one is renamed "<name>Nub", as on Harry.
// Some biped skeletons carry their own name instead of "bip01" (the Bloody
// Baron: "BARON", "BARON Pelvis"...): renamed to Harry's names.
func uniqueBoneNames(data []byte) []byte {
	out := make([]byte, len(data))
	copy(out, data)
	c, ok := readChunks(out)["REFSKELT"]
	if !ok || c.size < 120 {
		return out
	}
	boneName := func(i int) string {
		p := c.off + i*c.size
		n := string(out[p : p+64])
		if k := strings.IndexByte(n, 0); k >= 0 {
			n = n[:k]
		}
		return strings.TrimSpace(n)
	}
	// own biped prefix: root "X" with "X Pelvis" and no "bip01" bones
	prefix := ""
	if root := boneName(0); root != "" && !strings.EqualFold(root, "bip01") && !strings.Contains(root, " ") {
		hasPelvis, hasBip := false, false
		for i := 0; i < c.count; i++ {
			ln := strings.ToLower(boneName(i))
			hasPelvis = hasPelvis || ln == strings.ToLower(root)+" pelvis"
			hasBip = hasBip || strings.HasPrefix(ln, "bip01")
		}
		if hasPelvis && !hasBip {
			prefix = root
		}
	}
	seen := map[string]bool{}
	for i := 0; i < c.count; i++ {
		p := c.off + i*c.size
		n := boneName(i)
		if prefix != "" {
			if strings.EqualFold(n, prefix) {
				n = "bip01"
			} else if len(n) > len(prefix) && strings.EqualFold(n[:len(prefix)+1], prefix+" ") {
				n = "bip01 " + n[len(prefix)+1:]
			}
		}
		for k := 0; seen[strings.ToLower(n)]; k++ {
			if k == 0 {
				n += "Nub"
			} else {
				n = fmt.Sprintf("%s%d", strings.TrimRight(n, "0123456789"), k)
			}
		}
		seen[strings.ToLower(n)] = true
		if len(n) > 63 {
			n = n[:63]
		}
		var name [64]byte
		copy(name[:], n)
		copy(out[p:p+64], name[:])
	}
	return out
}

func chunkHeader(name string, flags int32, size, count int) []byte {
	h := make([]byte, 32)
	copy(h, name)
	binary.LittleEndian.PutUint32(h[20:], uint32(flags))
	binary.LittleEndian.PutUint32(h[24:], uint32(size))
	binary.LittleEndian.PutUint32(h[28:], uint32(count))
	return h
}

// retargetUC: the import lines for one retargeted character. The two
// notifies are the ones Harry's own animations have (spells are cast there).
func retargetUC(name string, tex []int, masked map[int]bool) string {
	var b strings.Builder
	fmt.Fprintf(&b, "#exec MESH MODELIMPORT MESH=%sMesh MODELFILE=Models\\%s.psk LODSTYLE=10\n", name, name)
	fmt.Fprintf(&b, "#exec ANIM IMPORT ANIM=%sAnims ANIMFILE=Models\\%sAnims.psa COMPRESS=1 MAXKEYS=999999 IMPORTSEQS=1\n", name, name)
	fmt.Fprintf(&b, "#exec ANIM DIGEST ANIM=%sAnims VERBOSE\n", name)
	fmt.Fprintf(&b, "#exec ANIM NOTIFY ANIM=%sAnims SEQ=Cast TIME=0.1 FUNCTION=Cast\n", name)
	fmt.Fprintf(&b, "#exec ANIM NOTIFY ANIM=%sAnims SEQ=SwordCast TIME=0.1 FUNCTION=Cast\n", name)
	fmt.Fprintf(&b, "#exec MESH DEFAULTANIM MESH=%sMesh ANIM=%sAnims\n", name, name)
	// Where the engine draws the pawn's weapon (as on Harry's own model).
	fmt.Fprintf(&b, "#exec MESH WEAPONATTACH MESH=%sMesh BONE=\"WeaponRight\"\n", name)
	fmt.Fprintf(&b, "#exec MESH WEAPONPOSITION MESH=%sMesh YAW=0 PITCH=128 ROLL=10 X=0.0 Y=0.0 Z=0.0\n", name)
	b.WriteString(textureUC(name, tex, masked))
	for _, i := range tex {
		fmt.Fprintf(&b, "#exec MESHMAP SETTEXTURE MESHMAP=%sMesh NUM=%d TEXTURE=%sTex%d\n", name, i, name, i)
	}
	return b.String()
}

// textureUC: the import lines of a character's textures. A masked one
// (glasses) is a PNG and keeps its see-through parts.
func textureUC(name string, tex []int, masked map[int]bool) string {
	var b strings.Builder
	for _, i := range tex {
		if masked[i] {
			fmt.Fprintf(&b, "#exec TEXTURE IMPORT NAME=%sTex%d FILE=Textures\\%sTex%d.png GROUP=Skins COMPRESSION=3 FLAGS=2\n", name, i, name, i)
			continue
		}
		fmt.Fprintf(&b, "#exec TEXTURE IMPORT NAME=%sTex%d FILE=Textures\\%sTex%d.bmp GROUP=Skins\n", name, i, name, i)
	}
	return b.String()
}

// propBone: bones of objects a character carries in the story (Filch's
// broom). Played as a character, the object is left out.
func propBone(name string) bool {
	return strings.Contains(strings.ToLower(name), "broom")
}

// withoutProps drops the triangles whose three points all hang mostly on a
// prop bone. Only the playable copy changes; the game's own model stays.
func withoutProps(char *skeleton, faces []byte, size int) ([]byte, int) {
	ch := char.ch
	ww, rw := ch["VTXW0000"], ch["RAWWEIGHTS"]
	if size < 6 || ww.size < 4 || rw.size < 12 {
		return faces, len(faces) / size
	}
	best := map[int32]struct {
		w float64
		b int32
	}{}
	for i := 0; i < rw.count; i++ {
		o := rw.off + i*rw.size
		w := f32(char.data, o)
		pt := int32(binary.LittleEndian.Uint32(char.data[o+4:]))
		b := int32(binary.LittleEndian.Uint32(char.data[o+8:]))
		if cur, ok := best[pt]; !ok || w > cur.w {
			best[pt] = struct {
				w float64
				b int32
			}{w, b}
		}
	}
	onProp := func(wedge int) bool {
		if wedge >= ww.count {
			return false
		}
		pt := int32(binary.LittleEndian.Uint32(char.data[ww.off+wedge*ww.size:]) & 0xffff)
		b, ok := best[pt]
		return ok && int(b.b) < len(char.names) && propBone(char.names[b.b])
	}
	out := make([]byte, 0, len(faces))
	for i := 0; i+size <= len(faces); i += size {
		f := faces[i : i+size]
		if onProp(int(binary.LittleEndian.Uint16(f))) && onProp(int(binary.LittleEndian.Uint16(f[2:]))) &&
			onProp(int(binary.LittleEndian.Uint16(f[4:]))) {
			continue
		}
		out = append(out, f...)
	}
	return out, len(out) / size
}

// turnedFace: an eye or brow bone whose rest pose is turned far away from
// Harry's (Dobby's face is built lying on its side). Harry's blinks would
// pull such a face inwards: it keeps its own rest pose. So do glasses: with
// the angle of Harry's they sat on the mouth.
func turnedFace(harry, char *skeleton, name string) bool {
	n := strings.ToLower(name)
	if n == "glasses" {
		return true
	}
	if !strings.HasPrefix(n, "eye") && !strings.HasPrefix(n, "brow") {
		return false
	}
	hi, ok1 := harry.has(name)
	ci, ok2 := char.has(name)
	if !ok1 || !ok2 {
		return false
	}
	hr, cr := harry.ch["REFSKELT"], char.ch["REFSKELT"]
	var dot float64
	for k := 0; k < 4; k++ {
		dot += float64(f32(harry.data, hr.off+hi*hr.size+76+4*k)) * float64(f32(char.data, cr.off+ci*cr.size+76+4*k))
	}
	return math.Abs(dot) < math.Cos(30*math.Pi/360) // more than 30 degrees apart
}

// headBone: neck, head and face (for OwnHead).
func headBone(ln string) bool {
	if ln == "bip01 neck" || ln == "bip01 head" {
		return true
	}
	for _, p := range []string{"face", "eye", "brow", "mouth", "jaw", "leftcorner", "rtcorner", "upperlip"} {
		if strings.HasPrefix(ln, p) {
			return true
		}
	}
	return false
}

// idlePose reads the first frame of the sequence Idle (or the first one)
// of an animation set: local pose per lower-case bone name, a repeated
// name counted like uniqueBoneNames ("<name>nub").
func idlePose(psa string) (map[string]bonePose, error) {
	b, err := os.ReadFile(psa)
	if err != nil {
		return nil, err
	}
	ch := readChunks(b)
	bn, info, keys := ch["BONENAMES"], ch["ANIMINFO"], ch["ANIMKEYS"]
	if bn.size != 120 || keys.size != 32 || info.size < 168 || bn.count == 0 || info.count == 0 {
		return nil, fmt.Errorf("%s: unexpected layout", filepath.Base(psa))
	}
	seq := 0
	for i := 0; i < info.count; i++ {
		o := info.off + i*info.size
		n := string(b[o : o+64])
		if k := strings.IndexByte(n, 0); k >= 0 {
			n = n[:k]
		}
		if strings.EqualFold(n, "idle") {
			seq = i
			break
		}
	}
	first := int(int32(binary.LittleEndian.Uint32(b[info.off+seq*info.size+160:])))
	out := map[string]bonePose{}
	for i := 0; i < bn.count; i++ {
		o := bn.off + i*bn.size
		n := string(b[o : o+64])
		if k := strings.IndexByte(n, 0); k >= 0 {
			n = n[:k]
		}
		n = strings.ToLower(strings.TrimSpace(n))
		if _, dup := out[n]; dup {
			n += "nub"
		}
		k := keys.off + (first*bn.count+i)*keys.size
		if k+keys.size > len(b) {
			return nil, fmt.Errorf("%s: short", filepath.Base(psa))
		}
		out[n] = bonePose{p: v3{f32(b, k), f32(b, k+4), f32(b, k+8)},
			q: quat{f32(b, k+12), f32(b, k+16), f32(b, k+20), f32(b, k+24)}}
	}
	return out, nil
}
