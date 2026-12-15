package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const sampleGameIni = "[URL]\r\nMap=Index.unr\r\n[Engine.Engine]\r\n;\tAudioDevice=ALAudio.ALAudioSubsystem\r\n;\tLanguage=ger\r\nGameEngine=Engine.GameEngine\r\n[Core.System]\r\nPaths=../Sounds/*.uax\r\nPaths=*.u\r\n[FrontEnd]\r\nFoo=1\r\n"

func countLang(t *testing.T, s string) (active []string) {
	t.Helper()
	section := ""
	for _, ln := range strings.Split(strings.ReplaceAll(s, "\r\n", "\n"), "\n") {
		tl := strings.TrimSpace(ln)
		if strings.HasPrefix(tl, "[") {
			section = tl
			continue
		}
		if strings.HasPrefix(strings.ToLower(tl), "language=") {
			active = append(active, section+" "+tl)
		}
	}
	return active
}

func TestSetGameLanguage(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "Default.ini")
	if err := os.WriteFile(path, []byte(sampleGameIni), 0o644); err != nil {
		t.Fatal(err)
	}
	for _, ext := range []string{"ger", "int", "int", "ger"} {
		if err := setGameLanguage(dir, ext, "ger"); err != nil {
			t.Fatal(err)
		}
		b, _ := os.ReadFile(path)
		// English text with German speech adds the speech path exactly once,
		// German text removes it again.
		n := strings.Count(string(b), "Paths=../Sounds/*.GER_uax")
		if (ext == "int" && n != 1) || (ext == "ger" && n != 0) {
			t.Fatalf("after %s: %d speech path lines\n%s", ext, n, b)
		}
		got := countLang(t, string(b))
		if len(got) != 1 || got[0] != "[Engine.Engine] Language="+ext {
			t.Fatalf("after %s: active Language lines = %v\n%s", ext, got, b)
		}
		if !strings.Contains(string(b), ";\tLanguage=ger") || !strings.Contains(string(b), "[FrontEnd]\r\nFoo=1") {
			t.Fatalf("other lines changed:\n%s", b)
		}
	}
}

func fakeGame(t *testing.T, texts []string, speech []string) string {
	t.Helper()
	root := t.TempDir()
	sys := filepath.Join(root, "System")
	snd := filepath.Join(root, "Sounds")
	_ = os.MkdirAll(sys, 0o755)
	_ = os.MkdirAll(snd, 0o755)
	for _, ext := range texts {
		_ = os.WriteFile(filepath.Join(sys, "HPMenu."+ext), nil, 0o644)
	}
	for _, f := range speech {
		_ = os.WriteFile(filepath.Join(snd, f), nil, 0o644)
	}
	return sys
}

func TestGameLanguage(t *testing.T) {
	// German retail copy: German + English text, only German speech.
	ger := fakeGame(t, []string{"int", "ger"}, []string{"AllDialog.GER_uax"})
	for lang, want := range map[string]string{"en": "int", "de": "ger", "fr": "int", "xx": "int"} {
		if got := gameLanguage(ger, lang); got != want {
			t.Errorf("german copy: gameLanguage(%q) = %q, want %q", lang, got, want)
		}
	}
	// English text there keeps the German speech.
	if got := speechFor(ger, "int"); got != "ger" {
		t.Errorf("german copy: speechFor(int) = %q, want ger", got)
	}
	eng := fakeGame(t, []string{"int"}, []string{"AllDialog.uax"})
	for lang, want := range map[string]string{"en": "int", "de": "int", "pl": "int"} {
		if got := gameLanguage(eng, lang); got != want {
			t.Errorf("english copy: gameLanguage(%q) = %q, want %q", lang, got, want)
		}
	}
	if got := speechFor(eng, "int"); got != "int" {
		t.Errorf("english copy: speechFor(int) = %q", got)
	}
	// No English text: the installed language.
	gerOnly := fakeGame(t, []string{"ger"}, []string{"AllDialog.GER_uax"})
	if got := gameLanguage(gerOnly, "fr"); got != "ger" {
		t.Errorf("german-only copy: gameLanguage(fr) = %q, want ger", got)
	}
	if got := gameLanguage(fakeGame(t, nil, nil), "en"); got != "" {
		t.Errorf("empty copy: got %q, want empty", got)
	}
}

func TestCleanName(t *testing.T) {
	cases := map[string]string{
		"  Hermine  ":            "Hermine",
		"a=b[c]\"d\\e":           "abcde",
		"Line\r\nBreak":          "LineBreak",
		"<script>x</script>":     "<script>x</script>", // shown via textContent only
		"ÄÖÜ ßöäü langer Name12": "ÄÖÜ ßöäü langer Nam",
	}
	for in, want := range cases {
		if got := cleanName(in, 19); got != want {
			t.Errorf("cleanName(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestValidCharacter(t *testing.T) {
	for id, want := range map[string]bool{
		"harry": true, "draco": true, "student1": true, "student1_0": true, "student1_7": true,
		"student1_8": false, "draco_1": false, "student1_x": false, "student1_10": false,
		"": false, "nobody": false, "../x": false,
	} {
		if got := validCharacter(id); got != want {
			t.Errorf("validCharacter(%q) = %v, want %v", id, got, want)
		}
	}
	if p := previewPrefix("student2_2"); p != "skhp2_genfemale1_2" {
		t.Errorf("previewPrefix = %q", p)
	}
	if p := previewPrefix("dumbledore"); p != "skProfDumbledore" {
		t.Errorf("previewPrefix = %q", p)
	}
}

func TestConfiguredLanguage(t *testing.T) {
	dir := t.TempDir()
	if got := configuredLanguage(dir); got != "int" {
		t.Errorf("no Default.ini: %q, want int", got)
	}
	path := filepath.Join(dir, "Default.ini")
	for ini, want := range map[string]string{
		sampleGameIni:                                          "int", // only a commented-out Language
		"[Engine.Engine]\r\nLanguage=GER\r\n":                  "ger",
		"[Core.System]\r\nLanguage=fre\r\n[Engine.Engine]\r\n": "int",
		"[Engine.Engine]\r\nLanguage=..\\x\r\n":                "int",
	} {
		if err := os.WriteFile(path, []byte(ini), 0o644); err != nil {
			t.Fatal(err)
		}
		if got := configuredLanguage(dir); got != want {
			t.Errorf("configuredLanguage(%q) = %q, want %q", ini, got, want)
		}
	}
}

func TestFollowMaps(t *testing.T) {
	dir := t.TempDir()
	maps := filepath.Join(dir, "Maps")
	if err := os.MkdirAll(maps, 0o755); err != nil {
		t.Fatal(err)
	}
	for _, n := range []string{"Adv1Willow.unr", "Entry.unr", "startup.unr", "bad name.unr", "notes.txt", "Ch1Rictusempra.unr"} {
		if err := os.WriteFile(filepath.Join(maps, n), nil, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if got := followMaps(dir); got != "ADV1WILLOW,CH1RICTUSEMPRA" {
		t.Fatalf("followMaps = %q", got)
	}
}
