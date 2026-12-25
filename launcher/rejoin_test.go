package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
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

// Closing the launcher does not end the game for good: Rejoin is there next
// time. Only the Leave button gives it up.
func TestQuitKeepsTheWayBack(t *testing.T) {
	t.Setenv("APPDATA", t.TempDir())
	if err := os.MkdirAll(filepath.Dir(rejoinPath()), 0o755); err != nil {
		t.Fatal(err)
	}
	for _, quit := range []bool{true, false} {
		a := testApp(t)
		a.room = &room{hostPK: "host", peerPK: "host", started: true, connected: true, startedAt: time.Now(),
			token: strings.Repeat("ab", 16), peer: &peerLink{closed: true}}
		if quit {
			a.Quit()
		} else {
			a.Leave()
		}
		_, err := os.Stat(rejoinPath())
		if (err == nil) != quit {
			t.Fatalf("quit=%v: rejoin record: %v", quit, err)
		}
	}
}

// The lobby list marks our own seat in a running game, and only while the
// host says that it still waits.
func TestWayBackNamesItsLobby(t *testing.T) {
	t.Setenv("APPDATA", t.TempDir())
	if err := os.MkdirAll(filepath.Dir(rejoinPath()), 0o755); err != nil {
		t.Fatal(err)
	}
	host := strings.Repeat("c", 64)
	for _, c := range []struct{ from, answer, want string }{
		{host, "wait", host}, {host, "no", ""}, {strings.Repeat("d", 64), "wait", ""},
	} {
		saveRejoin(rejoinRecord{HostPK: host, HostName: "Host", Token: strings.Repeat("ab", 16), At: time.Now().Unix()})
		a := testApp(t)
		a.mode, a.probeNo = "idle", "1"
		a.onProbeState(c.from, Signal{Reason: c.answer, Re: "1"})
		if got := a.State().RejoinID; got != c.want {
			t.Errorf("%s from %.4s: lobby %q, want %q", c.answer, c.from, got, c.want)
		}
	}
}
