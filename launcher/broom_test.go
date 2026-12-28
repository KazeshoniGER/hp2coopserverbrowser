package main

import (
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// The broom model of a character from the player's exported game files
// (skipped when they are not there).
func TestRetargetBroom(t *testing.T) {
	mesh := filepath.Join(previewDir(), "mesh")
	quid := filepath.Join(mesh, "skharryquidMesh.psk")
	psa := filepath.Join(previewDir(), "anim", "skHarryQuidAnims.psa")
	for _, p := range []string{quid, psa} {
		if _, err := os.Stat(p); err != nil {
			t.Skip("game files not exported")
		}
	}
	for _, c := range []string{"skHagridMesh", "skdobbyMesh", "skhermioneMesh", "skGoyleMesh", "skDraconia2Mesh", "skNHNickMesh", "skmoaningmyrtleMesh"} {
		psk, anim, mats, err := retargetBroomData(quid, psa, filepath.Join(mesh, c+".psk"))
		if err != nil {
			t.Fatalf("%s: %v", c, err)
		}
		s, err := parseSkeleton(psk, c)
		if err != nil {
			t.Fatalf("%s: %v", c, err)
		}
		orig, _ := loadSkeleton(filepath.Join(mesh, c+".psk"))
		// the character's bones keep their place under the new root
		first := 1
		if orig.names[0] == "lock dummy" {
			first = 0 // (the new root takes its place)
		}
		for i := 1 - first; i < len(orig.names); i++ {
			if d := vlen(vsub(orig.pos[i], s.pos[i+first])); d > 0.01 {
				t.Fatalf("%s: bone %s moved by %.3f", c, orig.names[i], d)
			}
		}
		q, _ := loadSkeleton(quid)
		for _, b := range broomBones {
			if d := vlen(vsub(q.at(b), s.at(b))); d > 0.01 {
				t.Fatalf("%s: broom bone %s moved by %.3f", c, b, d)
			}
		}
		for _, hb := range handBones {
			if _, ok := s.has(hb); !ok {
				t.Fatalf("%s: no %s", c, hb)
			}
		}
		// glasses sit as on the character's own model, not as on Harry's
		if gi, ok := orig.has("glasses"); ok {
			a := readChunks(anim)
			bn, keys, ref := a["BONENAMES"], a["ANIMKEYS"], orig.ch["REFSKELT"]
			for i := 0; i < bn.count; i++ {
				n := string(anim[bn.off+i*bn.size : bn.off+i*bn.size+64])
				if !strings.EqualFold(strings.TrimRight(n, "\x00 "), "glasses") {
					continue
				}
				var dot float64
				for k := 0; k < 4; k++ {
					dot += f32(anim, keys.off+i*keys.size+12+4*k) * f32(orig.data, ref.off+gi*ref.size+76+4*k)
				}
				if math.Abs(dot) < 0.999 {
					t.Fatalf("%s: glasses turned (%.3f)", c, dot)
				}
			}
		}
		ch := readChunks(psk)
		if ch["MATT0000"].count != mats+1 || len(anim) == 0 {
			t.Fatalf("%s: materials %d/%d", c, ch["MATT0000"].count, mats)
		}
	}
}
