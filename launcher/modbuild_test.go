package main

import (
	"os"
	"path/filepath"
	"testing"
)

// An M212 update or a re-installed co-op mod changes the packages the mod is
// compiled against: the stamp changes, so the mod is rebuilt. Our own
// packages do not count.
func TestDepsStamp(t *testing.T) {
	root := t.TempDir()
	sys := filepath.Join(root, "System")
	_ = os.MkdirAll(sys, 0o700)
	write := func(n, s string) {
		if err := os.WriteFile(filepath.Join(sys, n), []byte(s), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	write("Engine.u", "v1")
	write("HGame.u", "a")
	write(draconiaPkg+".u", "a")
	write("Engine.int", "x")
	s1 := depsStamp(root)
	write("HGame.u", "bb")
	write(draconiaPkg+".u", "bb")
	write("Engine.int", "yy")
	if depsStamp(root) != s1 {
		t.Error("stamp changed for our own packages or a non-package file")
	}
	write("Engine.u", "v22")
	if depsStamp(root) == s1 {
		t.Error("stamp did not change for a changed Engine.u")
	}
}

// HP2_GAME_ROOT set: the real game's mod must count as up to date right
// after a build (the build itself must not change any package it depends on).
func TestRealModUpToDate(t *testing.T) {
	root := os.Getenv("HP2_GAME_ROOT")
	if root == "" {
		t.Skip()
	}
	if !modUpToDate(root) {
		t.Error("mod not up to date after build")
	}
}
