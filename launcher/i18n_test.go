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
// (Windows-1252, one line).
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
			if _, err := enc.String(v); err != nil {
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
