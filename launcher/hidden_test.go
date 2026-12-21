package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestRunningLauncher(t *testing.T) {
	t.Setenv("APPDATA", t.TempDir())
	if err := os.MkdirAll(settingsDir(), 0o755); err != nil {
		t.Fatal(err)
	}
	answer := helloText
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/api/hello" {
			_, _ = w.Write([]byte(answer))
		}
	}))
	put := func(s string) { writeT(t, runningFile(), s) }
	if runningLauncher() != "" {
		t.Fatal("no file: nothing runs")
	}
	put(srv.URL + "/")
	if got := runningLauncher(); got != srv.URL+"/" {
		t.Fatalf("running launcher not found: %q", got)
	}
	for _, bad := range []string{"https://example.com/", "http://example.com:80/", "http://127.0.0.1/", srv.URL + "/x", srv.URL + "/?a=1", "file:///c:/", "x"} {
		put(bad)
		if got := runningLauncher(); got != "" {
			t.Fatalf("%q was accepted", bad)
		}
	}
	put(srv.URL + "/")
	answer = "something else"
	if runningLauncher() != "" {
		t.Fatal("another program on the port was taken for a launcher")
	}
	srv.Close()
	if runningLauncher() != "" {
		t.Fatal("a closed launcher was taken for a running one")
	}
}

func TestMoveTree(t *testing.T) {
	src, dst := t.TempDir(), filepath.Join(t.TempDir(), "\u015eahin \u0418\u0432\u0430\u043d")
	writeT(t, filepath.Join(src, "a.uc"), "a")
	writeT(t, filepath.Join(src, "Skins", "b.bmp"), "b")
	writeT(t, filepath.Join(dst, "a.uc"), "old")
	if err := moveTree(src, dst); err != nil {
		t.Fatal(err)
	}
	if readT(t, filepath.Join(dst, "a.uc")) != "a" || readT(t, filepath.Join(dst, "Skins", "b.bmp")) != "b" {
		t.Fatal("files are missing or old")
	}
}

func TestNoAccessMessage(t *testing.T) {
	if m := asMsg(&os.PathError{Op: "mkdir", Path: "x", Err: os.ErrPermission}); m.Key != "err.noAccess" {
		t.Fatalf("got %s", m.Key)
	}
}

func TestUIWatchNeverCame(t *testing.T) {
	var u uiWatch
	u.Open()
	if u.gone(time.Now().Add(time.Minute)) {
		t.Fatal("a slow start must not quit")
	}
	if !u.gone(time.Now().Add(uiNeverCame + time.Second)) {
		t.Fatal("no window ever came: should quit")
	}
}
