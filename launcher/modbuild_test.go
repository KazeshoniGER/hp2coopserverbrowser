package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// An M212 update or a re-installed co-op mod changes the packages the mod is
// compiled against: the stamp changes, so the mod is rebuilt. Our own
// packages do not count, but the game's own HGame.u (the Extended Mod's) does.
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
	write(extPkg+".u", "a")
	write("Engine.int", "x")
	s1 := depsStamp(root)
	write(draconiaPkg+".u", "bb")
	write(extPkg+".u", "bb")
	write("Engine.int", "yy")
	if depsStamp(root) != s1 {
		t.Error("stamp changed for our own packages or a non-package file")
	}
	write("Engine.u", "v22")
	if depsStamp(root) == s1 {
		t.Error("stamp did not change for a changed Engine.u")
	}
	// The game's own HGame.u (the Extended Mod's) is the base of ours.
	s2 := depsStamp(root)
	write("HGame.u", "ccc")
	if depsStamp(root) == s2 {
		t.Error("stamp did not change for a changed HGame.u of the game")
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

// The co-op mod's original classes are built into the launcher with the
// expected hashes and its license.
func TestBuiltInCoopSources(t *testing.T) {
	src, err := coopSources()
	if err != nil || len(src) != 8 {
		t.Fatalf("%d classes, want 8 (%v)", len(src), err)
	}
	if b, err := os.ReadFile(filepath.Join("modsrc", "coopmod", "LICENSE")); err != nil || !strings.Contains(string(b), "MIT License") {
		t.Error("the co-op mod's license is missing")
	}
}

// HP2_COOP_DIFF=1 (needs git): rewrites
// modsrc/coopmod-changes.diff, our changes against the pinned co-op mod.
// Run it after changing one of our copies of its classes.
func TestWriteCoopModDiff(t *testing.T) {
	if os.Getenv("HP2_COOP_DIFF") == "" {
		t.Skip()
	}
	tmp := t.TempDir()
	src, err := coopSources()
	if err != nil {
		t.Fatal(err)
	}
	a, b := filepath.Join(tmp, "a"), filepath.Join(tmp, "b")
	for n, orig := range src {
		ours, err := os.ReadFile(filepath.Join("modsrc", "HGame", n))
		if err != nil {
			continue // unchanged: taken from the original
		}
		_ = writeFileAll(filepath.Join(a, n), orig)
		_ = writeFileAll(filepath.Join(b, n), ours)
	}
	cmd := exec.Command("git", "-c", "core.autocrlf=false", "diff", "--no-index", "a", "b")
	cmd.Dir = tmp
	out, _ := cmd.Output() // exit code 1 = differences
	if len(out) == 0 {
		t.Fatal("empty diff")
	}
	if err := os.WriteFile(filepath.Join("modsrc", "coopmod-changes.diff"), out, 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestEnsureEditPackageBefore(t *testing.T) {
	plain := "[Editor.EditorEngine]\r\nEditPackages=Core\r\nEditPackages=HProps\r\nEditPackages=HGame\r\nEditPackages=M212Share\r\n"
	for name, c := range map[string]struct{ in, want string }{
		"missing (plain M212)": {plain, "[Editor.EditorEngine]\r\nEditPackages=Core\r\nEditPackages=HProps\r\nEditPackages=IpDrv\r\nEditPackages=HGame\r\nEditPackages=M212Share\r\n"},
		"already before":       {"EditPackages=IpDrv\r\nEditPackages=HGame\r\n", "EditPackages=IpDrv\r\nEditPackages=HGame\r\n"},
		"after HGame":          {"EditPackages=HGame\r\nEditPackages=IpDrv\r\nEditPackages=X\r\n", "EditPackages=IpDrv\r\nEditPackages=HGame\r\nEditPackages=X\r\n"},
		"no HGame":             {"EditPackages=Core\r\n", "EditPackages=Core\r\nEditPackages=IpDrv\r\n"},
	} {
		ini := filepath.Join(t.TempDir(), "Default.ini")
		if err := os.WriteFile(ini, []byte(c.in), 0o644); err != nil {
			t.Fatal(err)
		}
		if err := ensureEditPackageBefore(ini, "IpDrv", "HGame"); err != nil {
			t.Fatal(name, err)
		}
		if got, _ := os.ReadFile(ini); string(got) != c.want {
			t.Errorf("%s: got %q", name, got)
		}
	}
}
