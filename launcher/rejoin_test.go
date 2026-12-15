package main

import (
	"os"
	"strings"
	"testing"
)

// The launcher talks to the game in the mod's protocol.
func TestModProtoMatchesMod(t *testing.T) {
	b, err := os.ReadFile("modsrc/HGame/CoopManager.uc")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(b), `const PROTO = "`+modProto+`";`) {
		t.Fatalf("CoopManager.PROTO is not %q", modProto)
	}
}

func TestRejoinToken(t *testing.T) {
	a, b := newToken(), newToken()
	if !validToken(a) || a == b {
		t.Fatalf("bad tokens %q %q", a, b)
	}
	if tokenMatch("", "") || !tokenMatch(a, a) || tokenMatch(a, b) {
		t.Fatal("tokenMatch")
	}
	for _, s := range []string{"", "zz", strings.Repeat("g", 32), a + "0"} {
		if validToken(s) {
			t.Errorf("%q taken as a token", s)
		}
	}
}
