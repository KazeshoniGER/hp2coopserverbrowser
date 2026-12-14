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
		psk = append(psk, chunkHeader(n, c.flags, c.size, count)...)
		psk = append(psk, body...)
	}
	mats = char.ch["MATT0000"].count

	// ---- animations: Harry's rotations, the character's lengths ----
	anim, err := os.ReadFile(harryPSA)
	if err != nil {
		return nil, nil, 0, err
	}
	ach := readChunks(anim)
	bn, keys := ach["BONENAMES"], ach["ANIMKEYS"]
	if bn.size != 120 || keys.size != 32 || bn.count == 0 || keys.count%bn.count != 0 {
		return nil, nil, 0, fmt.Errorf("%s: unexpected layout", filepath.Base(harryPSA))
	}
	type fix struct {
		mode     int // 0 keep, 1 own length, 2 scale, 3 own rest pose (face)
		own      v3
		harryRef v3
		scale    float64
		ownQ     quat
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
		case b == 0:
			fixes[b] = fix{mode: 2, scale: legRatio}
		case ln == "weaponright" || ln == "weaponleft":
			fixes[b] = fix{mode: 2, scale: armRatio}
		case faceBone(n):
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
		if f.mode == 0 {
			continue
		}
		o := keys.off + k*keys.size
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
	return psk, out, mats, nil
}

// uniqueBoneNames: some models (Snape, Lucius, Lockhart) name the end
// point of a chain like the bone itself (two "bip01 Head"). Animations find
// bones by name, so the later one is renamed "<name>Nub", as on Harry.
func uniqueBoneNames(data []byte) []byte {
	out := make([]byte, len(data))
	copy(out, data)
	c, ok := readChunks(out)["REFSKELT"]
	if !ok || c.size < 120 {
		return out
	}
	seen := map[string]bool{}
	for i := 0; i < c.count; i++ {
		p := c.off + i*c.size
		n := string(out[p : p+64])
		if k := strings.IndexByte(n, 0); k >= 0 {
			n = n[:k]
		}
		n = strings.TrimSpace(n)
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
func retargetUC(name string, tex []int) string {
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
	for _, i := range tex {
		fmt.Fprintf(&b, "#exec TEXTURE IMPORT NAME=%sTex%d FILE=Textures\\%sTex%d.bmp GROUP=Skins\n", name, i, name, i)
		fmt.Fprintf(&b, "#exec MESHMAP SETTEXTURE MESHMAP=%sMesh NUM=%d TEXTURE=%sTex%d\n", name, i, name, i)
	}
	return b.String()
}
