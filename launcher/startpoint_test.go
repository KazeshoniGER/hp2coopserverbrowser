package main

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// Each chapter gives what the closed levels before it held, no card twice.
func TestChapterStarts(t *testing.T) {
	want := []struct{ spells, cards, beans int }{
		{0, 1, 34}, {1, 1, 34}, {1, 1, 34}, {2, 6, 153}, {3, 8, 222},
		{3, 14, 345}, {3, 19, 380}, {4, 19, 381}, {4, 25, 441}, {4, 25, 524},
	}
	for i := range chapters {
		g, ok := resolveStart("", "ch:"+itoa(i+1))
		if !ok || g.Map != mapOfChapter(chapters[i]) || g.GState != chapters[i] {
			t.Fatalf("chapter %d: %+v", i+1, g)
		}
		if len(g.Spells) != want[i].spells || len(g.Cards) != want[i].cards || g.Beans != want[i].beans {
			t.Errorf("chapter %d: %d spells, %d cards, %d beans", i+1, len(g.Spells), len(g.Cards), g.Beans)
		}
		if g.Bicorn != (g.GState == "GState070") {
			t.Errorf("chapter %d: bicorn %v", i+1, g.Bicorn)
		}
		c := slices.Clone(g.Cards)
		slices.Sort(c)
		if len(slices.Compact(c)) != len(g.Cards) {
			t.Errorf("chapter %d: a card twice: %v", i+1, g.Cards)
		}
	}
}

func TestStartInIni(t *testing.T) {
	root := t.TempDir()
	if err := os.MkdirAll(filepath.Join(root, "Maps"), 0o755); err != nil {
		t.Fatal(err)
	}
	for _, m := range []string{"Library_Night", "MyMap"} {
		if err := os.WriteFile(filepath.Join(root, "Maps", m+".unr"), nil, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	for id, want := range map[string][]string{
		"new":               {"StartGState=\r\n", "StartSpells=\r\n", "StartCards=\r\n", "StartBeans=0\r\n", "StartPoints=0\r\n", "bStartBicorn=False\r\n", "bFetch=False\r\n"},
		"map:MyMap":         {"StartGState=\r\n", "StartCards=\r\n", "StartBeans=0\r\n"},
		"map:Library_Night": {"StartGState=GState150\r\n", "StartSpells=Rictusempra,Skurge,Diffindo,Spongify\r\n", "StartBeans=381\r\n", "StartPoints=120\r\n"},
		"ch:4":              {"StartCards=7,4,46,6,42,55\r\n", "StartBeans=153\r\n", "StartPoints=60\r\n", "bStartBicorn=True\r\n"},
	} {
		g, ok := resolveStart(root, id)
		if !ok {
			t.Fatal(id)
		}
		p := filepath.Join(root, "HP2Coop.ini")
		if err := writeCoopIni(p, coopIni{gameStart: g}); err != nil {
			t.Fatal(err)
		}
		b, err := os.ReadFile(p)
		if err != nil {
			t.Fatal(err)
		}
		for _, w := range want {
			if !strings.Contains(string(b), w) {
				t.Errorf("%s: no %q in the ini", id, w)
			}
		}
	}
	if _, ok := resolveStart(root, "map:Missing"); ok {
		t.Error("a missing map")
	}
}
