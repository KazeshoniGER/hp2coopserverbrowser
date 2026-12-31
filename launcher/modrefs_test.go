package main

import (
	"path"
	"regexp"
	"strconv"
	"strings"
	"testing"
)

// The parts of HP2CoopExt are plain objects. The engine clears references to
// a freed actor only inside actors, so a plain object that remembers one
// crashes the game after the next save. They belong in CoopKeep.
func TestNoActorsKeptInPlainObjects(t *testing.T) {
	plain := regexp.MustCompile(`(?mi)^class\s+\w+\s+extends\s+(Object|CoopExt)\b`)
	field := regexp.MustCompile(`(?mi)^\s*var\b\s*(?:\([^)]*\))?\s*(?:(?:config|globalconfig|travel|transient|private)\s+)*([\w.]+)`)
	// values, resources, our own plain objects, and what lives as long as
	// the level or the game
	ok := map[string]bool{"int": true, "float": true, "string": true, "bool": true, "byte": true, "name": true,
		"vector": true, "rotator": true, "color": true, "class": true, "texture": true, "sound": true, "font": true,
		"mesh": true, "animation": true, "coopmanager": true, "coopkeep": true, "levelinfo": true, "baseconsole": true,
		"actor.ephysics": true, // an enum
		"hphud":          true} // CoopExtHud clears it at the end of each frame
	files, err := modFS.ReadDir("modsrc/HP2CoopExt")
	if err != nil {
		t.Fatal(err)
	}
	// (our own actor classes are no exception; a struct of a plain object is
	// one, its fields are checked below like all others)
	own := map[string]bool{}
	name := regexp.MustCompile(`(?mi)^class\s+(\w+)`)
	structs := regexp.MustCompile(`(?mi)^struct\s+(\w+)`)
	for _, f := range files {
		b, err := modFS.ReadFile(path.Join("modsrc/HP2CoopExt", f.Name()))
		if err != nil {
			t.Fatal(err)
		}
		if plain.Match(b) {
			own[strings.ToLower(string(name.FindSubmatch(b)[1]))] = true
			for _, m := range structs.FindAllSubmatch(b, -1) {
				own[strings.ToLower(string(m[1]))] = true
			}
		}
	}
	checked := 0
	for _, f := range files {
		b, err := modFS.ReadFile(path.Join("modsrc/HP2CoopExt", f.Name()))
		if err != nil {
			t.Fatal(err)
		}
		if !plain.Match(b) {
			continue
		}
		checked++
		for _, m := range field.FindAllStringSubmatch(string(b), -1) {
			typ := strings.ToLower(m[1])
			if !ok[typ] && !own[typ] {
				t.Errorf("%s keeps a %s: move it to CoopKeep", f.Name(), m[1])
			}
		}
	}
	if checked < 15 {
		t.Errorf("only %d classes checked", checked)
	}
}

// Another class can only read a list of up to 4096 bytes, a reference takes
// 8: longer lists in CoopKeep are reached through its functions. (The compiler
// says so too, but only after minutes.)
func TestLongListsStayInside(t *testing.T) {
	keep, err := modFS.ReadFile("modsrc/HP2CoopExt/CoopKeep.uc")
	if err != nil {
		t.Fatal(err)
	}
	files, err := modFS.ReadDir("modsrc/HP2CoopExt")
	if err != nil {
		t.Fatal(err)
	}
	long := regexp.MustCompile(`(?m)^var \w+ (\w+)\[(\d+)\]`)
	for _, m := range long.FindAllStringSubmatch(string(keep), -1) {
		if n, _ := strconv.Atoi(m[2]); n*8 < 4096 {
			continue
		}
		use := regexp.MustCompile(`(?i)Kept\.` + m[1] + `\b\s*[\[)]`)
		for _, f := range files {
			b, err := modFS.ReadFile(path.Join("modsrc/HP2CoopExt", f.Name()))
			if err != nil {
				t.Fatal(err)
			}
			if use.Match(b) {
				t.Errorf("%s reads %s[%s] of CoopKeep directly", f.Name(), m[1], m[2])
			}
		}
	}
}

// A class of ours that takes the place of one of the game's ("injects") moves
// the game's states to another class. A save of a version before that names
// the old ones: loading it crashes the game. So none is added to those that
// 0.1.10 had, except classes without states of their own; people, enemies and
// items are led from outside instead.
func TestNoNewClassesWithStatesReplaced(t *testing.T) {
	ok := map[string]bool{
		"hprop": true, "lumostrigger": true, // (ModFolder without the Extended Mod)
		"harry": true, "cutscene": true, "hphud": true, "feingamepage": true, "savepoint": true,
		"fequidpage": true, // no states, and no save names it
		"basespell": true, "whompwrcontroller": true,
		"quidditchcommentator": true, "quidditchcrowddialogmgr": true,
		"quidditchplayerdialogmgr": true, "quidditchtauntmgr": true, // no states
	}
	inj := regexp.MustCompile(`(?mi)^class\s+\w+\s+injects\s+(\w+)`)
	n := 0
	for _, dir := range []string{"modsrc/HGame", "modsrc/HP2CoopExt"} {
		files, err := modFS.ReadDir(dir)
		if err != nil {
			t.Fatal(err)
		}
		for _, f := range files {
			b, err := modFS.ReadFile(path.Join(dir, f.Name()))
			if err != nil {
				t.Fatal(err)
			}
			if m := inj.FindSubmatch(b); m != nil {
				n++
				if !ok[strings.ToLower(string(m[1]))] {
					t.Errorf("%s replaces %s: saves of older versions would not load", f.Name(), m[1])
				}
			}
		}
	}
	if n < 7 {
		t.Errorf("only %d replaced classes found", n)
	}
}
