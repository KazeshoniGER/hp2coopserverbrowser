package main

import (
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func signedFor(t *testing.T, priv ed25519.PrivateKey, info releaseInfo) []byte {
	t.Helper()
	raw, _ := json.Marshal(info)
	b, _ := json.Marshal(signedIndex{Info: string(raw), Sig: base64.StdEncoding.EncodeToString(ed25519.Sign(priv, raw))})
	return b
}

func testRelease(ver string, exe []byte) releaseInfo {
	sum := sha256.Sum256(exe)
	return releaseInfo{Kind: releaseKind, Version: ver, File: "HP2Coop-" + ver + ".exe", Size: int64(len(exe)), SHA256: hex.EncodeToString(sum[:])}
}

func TestVerifyIndex(t *testing.T) {
	pub, priv, _ := ed25519.GenerateKey(rand.Reader)
	otherPub, otherPriv, _ := ed25519.GenerateKey(rand.Reader)
	_ = otherPub
	good := testRelease("1.2.3", []byte("exe"))
	if _, err := verifyIndex(signedFor(t, priv, good), pub); err != nil {
		t.Fatalf("good release refused: %v", err)
	}
	// someone else's key (a stolen GitHub login without our key file)
	if _, err := verifyIndex(signedFor(t, otherPriv, good), pub); err == nil {
		t.Fatal("foreign signature accepted")
	}
	// changed after signing
	b := signedFor(t, priv, good)
	b = []byte(strings.Replace(string(b), good.SHA256, strings.Repeat("0", 64), 1))
	if _, err := verifyIndex(b, pub); err == nil {
		t.Fatal("tampered release accepted")
	}
	// signed, but odd contents
	for _, bad := range []releaseInfo{
		func() releaseInfo { r := good; r.Kind = "other"; return r }(),
		func() releaseInfo { r := good; r.File = "../evil.exe"; return r }(),
		func() releaseInfo { r := good; r.File = "HP2Coop-9.9.9.exe"; return r }(),
		func() releaseInfo { r := good; r.Size = maxExeBytes + 1; return r }(),
		func() releaseInfo { r := good; r.SHA256 = "xyz"; return r }(),
	} {
		if _, err := verifyIndex(signedFor(t, priv, bad), pub); err == nil {
			t.Fatalf("odd release accepted: %+v", bad)
		}
	}
	// signRelease's output must verify (pretty-printed index)
	pretty, _ := json.MarshalIndent(json.RawMessage(signedFor(t, priv, good)), "", "  ")
	if _, err := verifyIndex(pretty, pub); err != nil {
		t.Fatalf("pretty-printed index refused: %v", err)
	}
	if _, err := verifyIndex([]byte("{"), pub); err == nil {
		t.Fatal("broken json accepted")
	}
}

func TestNewerVersion(t *testing.T) {
	for _, c := range []struct {
		a, b string
		want bool
	}{
		{"0.2.0", "0.1.9", true}, {"0.10.0", "0.9.0", true}, {"1.0.0", "dev", true},
		{"0.1.0", "0.1.0", false}, {"0.1.0", "0.2.0", false}, {"dev", "0.1.0", false},
	} {
		if got := newerVersion(c.a, c.b); got != c.want {
			t.Errorf("newerVersion(%s, %s) = %v", c.a, c.b, got)
		}
	}
}

func TestUpdateCheck(t *testing.T) {
	pub, priv, _ := ed25519.GenerateKey(rand.Reader)
	idx := signedFor(t, priv, testRelease("99.0.0", []byte("exe")))
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/latest.json" {
			_, _ = w.Write(idx)
			return
		}
		http.NotFound(w, r)
	}))
	defer srv.Close()
	u := &updater{http: srv.Client(), base: srv.URL + "/", key: pub}
	u.Check(context.Background())
	st := u.State()
	if !st.Enabled || !st.Available || st.Latest != "99.0.0" || st.Error != nil {
		t.Fatalf("state %+v", st)
	}
	// without a key, nothing is asked or offered
	u2 := &updater{http: srv.Client(), base: srv.URL + "/"}
	u2.Check(context.Background())
	if st := u2.State(); st.Enabled || st.Available || st.Checked != 0 {
		t.Fatalf("keyless state %+v", st)
	}
	// a server without a release: quiet error, nothing offered
	u3 := &updater{http: srv.Client(), base: srv.URL + "/none/", key: pub}
	u3.Check(context.Background())
	if st := u3.State(); st.Available || st.Error == nil {
		t.Fatalf("missing release state %+v", st)
	}
}

func TestRestartArgs(t *testing.T) {
	got := strings.Join(restartArgs([]string{"-profile", "a", "-updated-from", "0.0.9", "--updated-from=0.0.8", "-no-browser"}, "0.1.2"), " ")
	if want := "-profile a -no-browser -updated-from 0.1.2"; got != want {
		t.Fatalf("got %q, want %q", got, want)
	}
}

func TestSetUpdatedFrom(t *testing.T) {
	old := version
	defer func() { version = old }()
	version = "0.1.3"
	for in, want := range map[string]string{"0.1.2": "0.1.2", "0.1.3": "", "0.2.0": "", "<b>x</b>": "", "": ""} {
		u := &updater{}
		u.SetUpdatedFrom(in)
		if u.st.UpdatedFrom != want {
			t.Errorf("%q: got %q, want %q", in, u.st.UpdatedFrom, want)
		}
	}
}
