package main

import (
	"os"
	"path/filepath"
	"testing"
)

// Set HP2_DRACONIA_IN to a folder with skHarryMesh.psk, skDracoMesh.psk,
// skDracoTex2.bmp, skhermioneMesh.psk and skhermioneTex0.bmp (exported from
// the game) to run this.
func TestBuildDraconia(t *testing.T) {
	in := os.Getenv("HP2_DRACONIA_IN")
	if in == "" {
		t.Skip("HP2_DRACONIA_IN not set")
	}
	out := os.Getenv("HP2_DRACONIA_OUT")
	if out == "" {
		out = t.TempDir()
	}
	p, f, err := BuildDraconia(DraconiaInputs{
		HarryPSK:        filepath.Join(in, "skHarryMesh.psk"),
		DracoPSK:        filepath.Join(in, "skDracoMesh.psk"),
		DracoFaceBMP:    filepath.Join(in, "skDracoTex2.bmp"),
		HermionePSK:     filepath.Join(in, "skhermioneMesh.psk"),
		HermioneSkinBMP: filepath.Join(in, "skhermioneTex0.bmp"),
	}, out)
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("%d points, %d faces", p, f)
}

func TestPyRandom(t *testing.T) {
	// Python: random.Random(1999).random() -> 0.11693838502394582
	if got := newPyRandom(1999).Random(); got != 0.11693838502394582 {
		t.Fatalf("got %v", got)
	}
}
