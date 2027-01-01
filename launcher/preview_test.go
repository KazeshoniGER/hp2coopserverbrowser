package main

import (
	"testing"
	"time"
)

// The mod build and the export of the models share the build instance: while
// one works there, the other has to wait.
func TestBuildFolderShared(t *testing.T) {
	t.Setenv("APPDATA", t.TempDir())
	root := t.TempDir() // no game: both end at once when it is their turn
	for name, work := range map[string]func(){
		"build":  func() { _ = BuildMod(root, nil) },
		"export": func() { new(previewCache).export(root) },
	} {
		done := make(chan bool)
		buildFolder.Lock()
		go func() { work(); close(done) }()
		select {
		case <-done:
			t.Errorf("%s did not wait", name)
		case <-time.After(200 * time.Millisecond):
		}
		buildFolder.Unlock()
		select {
		case <-done:
		case <-time.After(10 * time.Second):
			t.Fatalf("%s never got its turn", name)
		}
	}
}
