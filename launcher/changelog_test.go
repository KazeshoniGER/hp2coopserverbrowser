package main

import (
	"bytes"
	"os"
	"regexp"
	"testing"
)

// The launcher shows its own copy of CHANGELOG.md (build.ps1 makes it), and
// the page finds the versions in it, the newest being this one.
func TestChangelogBuiltIn(t *testing.T) {
	plain := func(b []byte, err error) []byte {
		if err != nil {
			t.Fatal(err)
		}
		return bytes.ReplaceAll(b, []byte("\r\n"), []byte("\n"))
	}
	built := plain(webFiles.ReadFile("web/changelog.md"))
	if !bytes.Equal(built, plain(os.ReadFile("../CHANGELOG.md"))) {
		t.Error("web/changelog.md is not CHANGELOG.md: run build.ps1 or copy it")
	}
	heads := regexp.MustCompile(`(?m)^## (\d+\.\d+\.\d+)$`).FindAllSubmatch(built, -1)
	if len(heads) < 10 {
		t.Fatalf("only %d versions found", len(heads))
	}
	if v := bytes.TrimSpace(plain(os.ReadFile("../VERSION"))); !bytes.Equal(heads[0][1], v) {
		t.Errorf("newest section is %s, VERSION is %s", heads[0][1], v)
	}
	// (every packet says it: games of different versions do not play together)
	if modProto != "HPCOOP|"+string(heads[0][1]) {
		t.Errorf("modProto is %s, the version %s", modProto, heads[0][1])
	}
}
