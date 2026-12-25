package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestKeyRowsAt(t *testing.T) {
	free := strings.Split("blank,label,car:x,,label,quid:y,,label,duel:z,,,,label,ingame:Jump,", ",")
	full := append([]string{}, free...)
	full[10] = "duel:w"
	for _, c := range []struct {
		name string
		rows []string
		want int
	}{
		{"the game's list", free, 10}, {"first column full", full, 14}, {"short list", []string{"label", "a:b"}, 10},
		{"empty", nil, 10}, {"there already", append(append([]string{}, free...), "ingame:quicksave"), -1},
	} {
		if got := keyRowsAt(c.rows); got != c.want {
			t.Errorf("%s: %d, want %d", c.name, got, c.want)
		}
	}
}

// The instance's lists have our rows, each name at its command; the game's
// own files stay as they were, also where they were links before.
func TestAddKeyRows(t *testing.T) {
	base, sys := t.TempDir(), t.TempDir()
	files := map[string]string{
		"M212ControlMap.gin":      "label\r\ningame:Jump\r\n",
		"M212ControlMap_Lang.int": "Head\r\nJump",
		"M212ControlMap_Lang.ger": "Kopf\r\nSpr\xfcnge\r\n",
	}
	for n, s := range files {
		if err := os.WriteFile(filepath.Join(base, n), []byte(s), 0o644); err != nil {
			t.Fatal(err)
		}
		_ = os.Link(filepath.Join(base, n), filepath.Join(sys, n))
	}
	for range 2 {
		if err := syncSystem(base, sys, true); err != nil {
			t.Fatal(err)
		}
		if err := addKeyRows(base, sys); err != nil {
			t.Fatal(err)
		}
	}
	read := func(dir, n string) []string {
		b, err := os.ReadFile(filepath.Join(dir, n))
		if err != nil {
			t.Fatal(err)
		}
		return strings.Split(string(b), "\r\n")
	}
	for n, s := range files {
		if got := strings.Join(read(base, n), "\r\n"); got != s {
			t.Errorf("the game's %s changed: %q", n, got)
		}
		rows := read(sys, n)
		want := []string{"Localization.HP2Coop.QuickButtonText", "Localization.HP2Coop.QuickLoadText"}
		if strings.HasSuffix(n, ".gin") {
			want = []string{"ingame:QuickSave", "ingame:QuickLoad"}
		}
		if len(rows) != 12 || rows[10] != want[0] || rows[11] != want[1] || rows[1] != strings.Split(s, "\r\n")[1] {
			t.Errorf("%s: %q", n, rows)
		}
	}
}

// The page finds the names in the text file, in letters the game's fonts have.
func TestKeyPageTexts(t *testing.T) {
	for lang := range gameTexts {
		for _, r := range keyRows {
			if gameTexts[lang][r.text] == "" {
				t.Errorf("%s: no %s", lang, r.text)
			}
		}
	}
	if s := gameTextFile("de"); !strings.HasSuffix(s, "\r\n[all]\r\nQuickButtonText=Schnellspeichern\r\nQuickLoadText=Schnellladen\r\n") {
		t.Errorf("%.200q", s)
	}
	if s := keyPageIni("zh"); !strings.Contains(s, "=Quick load") {
		t.Errorf("%q", s)
	}
}
