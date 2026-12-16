package main

import (
	"os"
	"path/filepath"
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
	for _, c := range []string{"skHagridMesh", "skdobbyMesh", "skhermioneMesh"} {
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
		for i := range orig.names {
			if d := vlen(vsub(orig.pos[i], s.pos[i+1])); d > 0.01 {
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
		ch := readChunks(psk)
		if ch["MATT0000"].count != mats+1 || len(anim) == 0 {
			t.Fatalf("%s: materials %d/%d", c, ch["MATT0000"].count, mats)
		}
	}
}
