package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const sampleGameIni = "[URL]\r\nMap=Index.unr\r\n[Engine.Engine]\r\n;\tAudioDevice=ALAudio.ALAudioSubsystem\r\n;\tLanguage=ger\r\nGameEngine=Engine.GameEngine\r\n[FrontEnd]\r\nFoo=1\r\n"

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
	for _, ext := range []string{"ger", "int", "int"} {
		if err := setGameLanguage(dir, ext); err != nil {
			t.Fatal(err)
		}
		b, _ := os.ReadFile(path)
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
	// German retail copy: German + English text, only German speech
	// (like the copy this was developed with). English must NOT be chosen,
	// otherwise all characters are silent.
	ger := fakeGame(t, []string{"int", "ger"}, []string{"AllDialog.GER_uax"})
	for lang, want := range map[string]string{"en": "ger", "de": "ger", "fr": "ger", "xx": "ger"} {
		if got := gameLanguage(ger, lang); got != want {
			t.Errorf("german copy: gameLanguage(%q) = %q, want %q", lang, got, want)
		}
	}
	// English copy: English text + speech.
	eng := fakeGame(t, []string{"int"}, []string{"AllDialog.uax"})
	for lang, want := range map[string]string{"en": "int", "de": "int", "pl": "int"} {
		if got := gameLanguage(eng, lang); got != want {
			t.Errorf("english copy: gameLanguage(%q) = %q, want %q", lang, got, want)
		}
	}
	// Copy with German and English speech: both selectable.
	both := fakeGame(t, []string{"int", "ger"}, []string{"AllDialog.uax", "AllDialog.GER_uax"})
	for lang, want := range map[string]string{"en": "int", "de": "ger", "fr": "int"} {
		if got := gameLanguage(both, lang); got != want {
			t.Errorf("both: gameLanguage(%q) = %q, want %q", lang, got, want)
		}
	}
	// Unknown layout: leave the setting alone.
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
