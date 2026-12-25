package main

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"golang.org/x/text/encoding/charmap"
)

// uiStrings parses web/i18n.js into language -> key -> text.
func uiStrings(t *testing.T) map[string]map[string]string {
	t.Helper()
	b, err := webFiles.ReadFile("web/i18n.js")
	if err != nil {
		t.Fatal(err)
	}
	src := string(b)
	head := regexp.MustCompile(`\n  ([a-z]{2}): \{\n`)
	entry := regexp.MustCompile(`(?m)^\s*"([\w.\-]+)":\s*"((?:[^"\\]|\\.)*)"`)
	idx := head.FindAllStringSubmatchIndex(src, -1)
	out := map[string]map[string]string{}
	for i, m := range idx {
		end := len(src)
		if i+1 < len(idx) {
			end = idx[i+1][0]
		}
		lang := src[m[2]:m[3]]
		out[lang] = map[string]string{}
		for _, e := range entry.FindAllStringSubmatch(src[m[1]:end], -1) {
			out[lang][e[1]] = e[2]
		}
	}
	return out
}

// Every offered language has every launcher text.
func TestUITranslationsComplete(t *testing.T) {
	ui := uiStrings(t)
	en := ui["en"]
	if len(en) < 50 {
		t.Fatalf("could not parse i18n.js (en has %d keys)", len(en))
	}
	for lang := range languages {
		got, ok := ui[lang]
		if !ok {
			t.Errorf("language %s missing in i18n.js", lang)
			continue
		}
		for k := range en {
			if _, ok := got[k]; !ok {
				t.Errorf("%s: missing %q", lang, k)
			}
		}
	}
}

// Every message key the Go code sends to the UI has an English text.
func TestUIMessageKeysExist(t *testing.T) {
	en := uiStrings(t)["en"]
	files, _ := filepath.Glob("*.go")
	re := regexp.MustCompile(`\b[ME]\("([a-zA-Z][\w.]+)"`)
	for _, f := range files {
		if strings.HasSuffix(f, "_test.go") {
			continue
		}
		b, _ := os.ReadFile(f)
		for _, m := range re.FindAllStringSubmatch(string(b), -1) {
			if strings.HasSuffix(m[1], ".") {
				continue // prefix of a key built at runtime
			}
			if _, ok := en[m[1]]; !ok {
				t.Errorf("%s: message key %q has no text in i18n.js", f, m[1])
			}
		}
	}
}

// Every offered language has every in-game text, and the game can show it
// (Windows-1252 or a Windows font, one line).
func TestGameTextsComplete(t *testing.T) {
	enc := charmap.Windows1252.NewEncoder()
	for lang := range languages {
		m, ok := gameTexts[lang]
		if !ok {
			t.Errorf("in-game texts missing for %s", lang)
			continue
		}
		for _, k := range gameTextKeys {
			v, ok := m[k]
			if !ok || v == "" {
				t.Errorf("%s: missing in-game text %s", lang, k)
				continue
			}
			// letters beyond Windows-1252 only with a Windows font that has them
			if _, err := enc.String(v); err != nil && nativeFont[lang] == "" {
				t.Errorf("%s %s: not Windows-1252: %q", lang, k, v)
			}
			if strings.ContainsAny(v, "\r\n") {
				t.Errorf("%s %s: line break", lang, k)
			}
		}
		for k := range m {
			if !strings.Contains(strings.Join(gameTextKeys, ","), k) {
				t.Errorf("%s: unknown in-game key %s", lang, k)
			}
		}
	}
}

// readGameTexts parses a localization file written by writeGameTexts
// (Windows-1252) into its lines and its [CoopManager] keys.
func readGameTexts(t *testing.T, path string) (lines []string, kv map[string]string) {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	s := gameFileText(b)
	if !strings.HasSuffix(s, "\r\n") || strings.Contains(strings.ReplaceAll(s, "\r\n", ""), "\n") {
		t.Errorf("%s: not CRLF", path)
	}
	lines = strings.Split(strings.TrimSuffix(s, "\r\n"), "\r\n")
	kv = map[string]string{}
	for _, ln := range lines[2:] {
		if ln == "[all]" {
			break // the page of key bindings: keyrows_test.go
		}
		k, v, ok := strings.Cut(ln, "=")
		if !ok {
			t.Errorf("%s: bad line %q", path, ln)
		}
		kv[k] = v
	}
	return lines, kv
}

// The mod's texts land in HP2Coop.<game language> in the launcher language,
// with English in HP2Coop.int for the engine's fallback.
func TestWriteGameTexts(t *testing.T) {
	dir := t.TempDir()
	if err := writeGameTexts(dir, "ger", "fr"); err != nil {
		t.Fatal(err)
	}
	for ext, lang := range map[string]string{"ger": "fr", "int": "en"} {
		lines, kv := readGameTexts(t, filepath.Join(dir, "HP2Coop."+ext))
		if lines[0] != gameTextMarker || lines[1] != "[CoopManager]" {
			t.Errorf("HP2Coop.%s: header %q", ext, lines[:2])
		}
		if len(kv) != len(gameTextKeys) {
			t.Errorf("HP2Coop.%s: %d keys, want %d", ext, len(kv), len(gameTextKeys))
		}
		for _, k := range gameTextKeys {
			if kv[k] != gameTexts[lang][k] {
				t.Errorf("HP2Coop.%s %s = %q, want %q", ext, k, kv[k], gameTexts[lang][k])
			}
		}
	}

	// English game text: the launcher language goes into HP2Coop.int itself,
	// and a file of ours from an earlier start is replaced.
	if err := writeGameTexts(dir, "int", "de"); err != nil {
		t.Fatal(err)
	}
	if _, kv := readGameTexts(t, filepath.Join(dir, "HP2Coop.int")); kv["MsgWaiting"] != gameTexts["de"]["MsgWaiting"] {
		t.Errorf("HP2Coop.int not rewritten in German: %q", kv["MsgWaiting"])
	}

	if err := writeGameTexts(dir, `..\x`, "de"); err == nil {
		t.Error("invalid language extension accepted")
	}
}

// A HP2Coop.<ext> the game or someone else shipped is never overwritten, and
// the start goes on.
func TestWriteGameTextsKeepsForeignFile(t *testing.T) {
	dir := t.TempDir()
	foreign := "[SomeClass]\r\nText=shipped\r\n"
	path := filepath.Join(dir, "HP2Coop.ger")
	if err := os.WriteFile(path, []byte(foreign), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := writeGameTexts(dir, "ger", "de"); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(path); string(b) != foreign {
		t.Errorf("foreign HP2Coop.ger changed: %q", b)
	}
	if _, kv := readGameTexts(t, filepath.Join(dir, "HP2Coop.int")); kv["MsgWaiting"] != gameTexts["en"]["MsgWaiting"] {
		t.Errorf("HP2Coop.int not written next to a foreign HP2Coop.ger")
	}
}

// Values can never break out of their line.
func TestGameTextIniOneLine(t *testing.T) {
	old := gameTexts["en"]["MsgWaiting"]
	gameTexts["en"]["MsgWaiting"] = "a\r\n[Engine.Engine]\nb"
	defer func() { gameTexts["en"]["MsgWaiting"] = old }()
	for _, ln := range strings.Split(strings.TrimSuffix(gameTextIni("en"), "\r\n"), "\r\n") {
		if !strings.Contains(ln, "=") || strings.HasPrefix(ln, "[") || strings.Contains(ln, "\n") {
			t.Errorf("bad line %q", ln)
		}
	}
}

// Files of the earlier HGame.<lang> layout are removed, foreign ones kept.
func TestOldTextFilesRemoved(t *testing.T) {
	dir := t.TempDir()
	own := filepath.Join(dir, "HGame.ger")
	foreign := filepath.Join(dir, "HGame.int")
	pkg := filepath.Join(dir, "HGame.u")
	_ = os.WriteFile(own, []byte(gameTextMarker+"\r\n[CoopManager]\r\n"), 0o600)
	_ = os.WriteFile(foreign, []byte("[Something]\r\n"), 0o600)
	_ = os.WriteFile(pkg, []byte(gameTextMarker), 0o600)
	if err := writeGameTexts(dir, "ger", "de"); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(own); err == nil {
		t.Error("old HGame.ger of the launcher not removed")
	}
	for _, f := range []string{foreign, pkg, filepath.Join(dir, "HP2Coop.ger"), filepath.Join(dir, "HP2Coop.int")} {
		if _, err := os.Stat(f); err != nil {
			t.Errorf("%s missing: %v", filepath.Base(f), err)
		}
	}
}

// Files with letters beyond Windows-1252 are written as UTF-16 and read back
// unchanged; the rest stays Windows-1252 (umlauts).
func TestGameFileEncoding(t *testing.T) {
	for _, s := range []string{"Grüße=Käse", "Wait=等待 {name}", ""} {
		b := gameFileBytes(s)
		uni := len(b) >= 2 && b[0] == 0xFF && b[1] == 0xFE
		if want := strings.ContainsRune(s, '等'); uni != want {
			t.Errorf("%q: UTF-16 = %v", s, uni)
		}
		if got := gameFileText(b); got != s {
			t.Errorf("round trip %q -> %q", s, got)
		}
	}
	// a Chinese text file written earlier is recognised as ours
	dir := t.TempDir()
	if err := writeGameTexts(dir, "int", "zh"); err != nil {
		t.Fatal(err)
	}
	if err := writeGameTexts(dir, "int", "zh"); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(filepath.Join(dir, "HP2Coop.int"))
	if s := gameFileText(b); !strings.HasPrefix(s, gameTextMarker) || !strings.Contains(s, gameTexts["zh"]["MsgConnected"]) {
		t.Errorf("Chinese text file not written: %q", s[:min(len(s), 80)])
	}
}
