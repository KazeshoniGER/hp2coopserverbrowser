package main

import (
	"os"
	"path/filepath"
	"testing"
)

// The game's textures land where the import lines look for them; lines in
// comments, textures the game does not have and paths outside Textures get
// no file, and files of an older build go.
func TestWriteTextures(t *testing.T) {
	in, out := t.TempDir(), t.TempDir()
	for p, s := range map[string]string{"Icons/Knob.png": "knob", "HiddenPawn.png": "pawn", "Icons/Old.png": "old", "Icons/Evil.png": "evil"} {
		if err := writeFileAll(filepath.Join(in, filepath.FromSlash(p)), []byte(s)); err != nil {
			t.Fatal(err)
		}
	}
	stale := filepath.Join(out, "Textures", "Stale.png")
	if err := writeFileAll(stale, []byte("x")); err != nil {
		t.Fatal(err)
	}
	f := &ucFile{class: "FEBook", content: `class FEBook extends Object;
#exec Texture Import File=Textures\Icons\KNOB.PNG	GROUP=Icons	Name=Knob COMPRESSION=P8 Flags=2
#EXEC TEXTURE IMPORT NAME=HiddenPawn FILE="Textures\HiddenPawn.png"
//#exec Texture Import File=Textures\A.png GROUP=Icons Name=Old
/*
#exec Texture Import File=Textures\B.png GROUP=Icons Name=Old
*/
#exec Texture Import File=Textures\DeusEx.png GROUP=FEBook Name=FEDX
#exec Texture Import File=Textures\..\..\C.png GROUP=Icons Name=Evil
#exec Texture Import File=C:\D.png GROUP=Icons Name=Evil
`}
	if err := writeTextures([]*ucFile{f}, in, out); err != nil {
		t.Fatal(err)
	}
	for p, want := range map[string]string{"Textures/Icons/KNOB.PNG": "knob", "Textures/HiddenPawn.png": "pawn"} {
		if b, err := os.ReadFile(filepath.Join(out, filepath.FromSlash(p))); err != nil || string(b) != want {
			t.Errorf("%s: %q, %v", p, b, err)
		}
	}
	n := 0
	_ = filepath.WalkDir(filepath.Dir(out), func(p string, d os.DirEntry, err error) error {
		if err == nil && !d.IsDir() && filepath.Dir(filepath.Dir(p)) != in && filepath.Dir(p) != in {
			n++
		}
		return nil
	})
	if n != 2 {
		t.Errorf("%d files written, want 2", n)
	}
}
