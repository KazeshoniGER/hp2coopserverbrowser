package main

import (
	"os"
	"path/filepath"
	"testing"
)

// The Pink Lady's back from the player's exported game files (skipped when
// they are not there).
func TestLadyBack(t *testing.T) {
	dir := os.Getenv("HP2_LADY_OUT")
	if dir == "" {
		dir = t.TempDir()
	}
	for _, f := range []string{"mesh/" + ladyMesh + ".psk", "mesh/skHarryMesh.psk", "mesh/skharryquidMesh.psk", "Skins/skpinkladyTex1.bmp"} {
		b, err := os.ReadFile(filepath.Join(previewDir(), f))
		if err != nil {
			t.Skip("game files not exported")
		}
		if err := writeFileAll(filepath.Join(dir, f), b); err != nil {
			t.Fatal(err)
		}
	}
	psk := filepath.Join(dir, "mesh", ladyMesh+".psk")
	for round := 0; round < 2; round++ { // the second time nothing is left to do
		if err := completeModels(dir); err != nil {
			t.Fatal(err)
		}
		s, err := loadSkeleton(psk)
		if err != nil {
			t.Fatal(err)
		}
		if n := s.ch["MATT0000"].count; n != 4 {
			t.Fatalf("%d materials", n)
		}
		// every point hangs on the skeleton with its full weight
		sum := make([]float64, s.ch["PNTS0000"].count)
		w := s.ch["RAWWEIGHTS"]
		for i := 0; i < w.count; i++ {
			o := w.off + i*w.size
			sum[int(s.data[o+4])|int(s.data[o+5])<<8] += f32(s.data, o)
		}
		for i, x := range sum {
			if x < 0.98 || x > 1.02 {
				t.Fatalf("point %d: weight %.3f", i, x)
			}
		}
	}
	if _, err := os.Stat(filepath.Join(dir, "Skins", "skpinkladyTex3.bmp")); err != nil {
		t.Fatal(err)
	}
	// the preview, walking and broom models take the new part along
	anim := filepath.Join(previewDir(), "anim")
	posed, err := makePosed(psk, filepath.Join(anim, "skHarryAnims.psa"), 1)
	if err != nil {
		t.Fatal(err)
	}
	if err := writeFileAll(filepath.Join(dir, "posed", ladyMesh+".psk"), posed); err != nil {
		t.Fatal(err)
	}
	mesh := filepath.Join(dir, "mesh")
	broom, _, mats, err := retargetBroomData(filepath.Join(mesh, "skharryquidMesh.psk"), filepath.Join(anim, "skHarryQuidAnims.psa"), psk)
	if err != nil {
		t.Fatal(err)
	}
	if n := readChunks(broom)["MATT0000"].count; mats != 4 || n != 5 {
		t.Fatalf("broom model: %d and %d materials", mats, n)
	}
}
