package main

import (
	"io/fs"
	"regexp"
	"strings"
	"testing"
)

// Every text the mod asks for by name exists in every language.
func TestModTextsExist(t *testing.T) {
	asks := regexp.MustCompile(`\bText\("([A-Za-z0-9]+)"\)`)
	n := 0
	err := fs.WalkDir(modFS, "modsrc", func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(p, ".uc") {
			return err
		}
		b, err := modFS.ReadFile(p)
		if err != nil {
			return err
		}
		for _, m := range asks.FindAllStringSubmatch(string(b), -1) {
			n++
			for lang, texts := range gameTexts {
				if texts[m[1]] == "" {
					t.Errorf("%s asks for %s: not in %s", p, m[1], lang)
				}
			}
		}
		return nil
	})
	if err != nil || n < 50 {
		t.Fatalf("read %d texts: %v", n, err)
	}
}
