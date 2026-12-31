package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func writeT(t *testing.T, p, s string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(s), 0o644); err != nil {
		t.Fatal(err)
	}
}

func readT(t *testing.T, p string) string {
	t.Helper()
	b, err := os.ReadFile(p)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

// fakeM212: a game folder with M212's marker files.
func fakeM212(t *testing.T) string {
	g := t.TempDir()
	for _, f := range []string{"game.exe", "UCC.exe", "M212Share.u", "Core.dll", "Engine.u", "HGame.u", "HGame.int", "DefUser.ini"} {
		writeT(t, filepath.Join(g, "System", f), "game "+f)
	}
	writeT(t, filepath.Join(g, "System", "Default.ini"), "[Core.System]\r\nUserFolder=Harry - Coding Evolved\r\n[WinDrv.WindowsClient]\r\nStartupFullscreen=True\r\n;CaptureMouse=True\r\n")
	writeT(t, filepath.Join(g, "System", "Help", "readme.txt"), "help")
	writeT(t, filepath.Join(g, "Maps", "Adv1Willow.unr"), "map")
	return g
}

func TestEnsureInstanceLeavesTheGameAlone(t *testing.T) {
	g := fakeM212(t)
	if !isGameRoot(g) {
		t.Fatal("fake game not recognised")
	}
	sys, err := ensureInstance(g, "P1", true)
	if err != nil {
		t.Fatal(err)
	}
	// Linked game files are the game's.
	if readT(t, filepath.Join(sys, "HGame.u")) != "game HGame.u" {
		t.Fatal("HGame.u not linked")
	}
	if readT(t, filepath.Join(filepath.Dir(sys), "Maps", "Adv1Willow.unr")) != "map" {
		t.Fatal("Maps not linked")
	}
	if readT(t, filepath.Join(sys, "Help", "readme.txt")) != "help" {
		t.Fatal("System sub folder not linked")
	}
	// Own settings: user folder and window of the instance.
	def := readT(t, filepath.Join(sys, "Default.ini"))
	if !strings.Contains(def, "UserFolder=HP2Coop-P1") || !strings.Contains(def, "StartupFullscreen=False") || !strings.Contains(def, ";CaptureMouse=True") {
		t.Fatalf("instance Default.ini: %q", def)
	}
	if readT(t, filepath.Join(sys, "User.ini")) != "game DefUser.ini" || readT(t, filepath.Join(sys, "DefUser.ini")) != "game DefUser.ini" {
		t.Fatal("User.ini / DefUser.ini not set up")
	}
	// Writing the instance's settings never reaches the game's.
	writeT(t, filepath.Join(sys, "Default.ini"), "changed")
	writeT(t, filepath.Join(sys, "DefUser.ini"), "changed")
	if !strings.Contains(readT(t, filepath.Join(g, "System", "Default.ini")), "Harry - Coding Evolved") || readT(t, filepath.Join(g, "System", "DefUser.ini")) != "game DefUser.ini" {
		t.Fatal("the game's settings changed")
	}
	// The mod folder points at Mod.
	writeT(t, filepath.Join(modDir(g), "System", "HGame.u"), "ours")
	if readT(t, filepath.Join(filepath.Dir(sys), "ModFolders", "HP2Coop", "System", "HGame.u")) != "ours" {
		t.Fatal("mod folder does not show Mod")
	}
	// The game itself got nothing new.
	ents, _ := os.ReadDir(filepath.Join(g, "System"))
	if len(ents) != 10 {
		t.Fatalf("the game's System folder changed: %d entries", len(ents))
	}

	// An update of the game replaces a file: the instance follows it.
	if err := os.Remove(filepath.Join(g, "System", "Engine.u")); err != nil {
		t.Fatal(err)
	}
	writeT(t, filepath.Join(g, "System", "Engine.u"), "new engine")
	if _, err := ensureInstance(g, "P1", true); err != nil {
		t.Fatal(err)
	}
	if readT(t, filepath.Join(sys, "Engine.u")) != "new engine" {
		t.Fatal("instance kept the old Engine.u")
	}
	// Its own settings stay.
	if readT(t, filepath.Join(sys, "Default.ini")) != "changed" {
		t.Fatal("instance settings were reset")
	}
}

func TestEnsureJunctionKeepsARealFolder(t *testing.T) {
	d := t.TempDir()
	target := filepath.Join(d, "target")
	writeT(t, filepath.Join(target, "a.txt"), "a")
	own := filepath.Join(d, "own")
	writeT(t, filepath.Join(own, "mine.txt"), "mine")
	if err := ensureJunction(own, target); err != nil {
		t.Fatal(err)
	}
	if readT(t, filepath.Join(own, "mine.txt")) != "mine" {
		t.Fatal("a real folder was replaced")
	}
	// A junction to another place is pointed at the right one.
	other := filepath.Join(d, "other")
	writeT(t, filepath.Join(other, "b.txt"), "b")
	link := filepath.Join(d, "link")
	if err := makeJunction(link, other); err != nil {
		t.Fatal(err)
	}
	if err := ensureJunction(link, target); err != nil {
		t.Fatal(err)
	}
	if readT(t, filepath.Join(link, "a.txt")) != "a" || readT(t, filepath.Join(other, "b.txt")) != "b" {
		t.Fatal("junction not moved, or its old target touched")
	}
}

// A game folder copied to another PC: the instances have files where the links
// were, the mod of that day among them.
func TestCopiedInstanceIsLinkedAgain(t *testing.T) {
	g := fakeM212(t)
	writeT(t, filepath.Join(modDir(g), "System", "HGame.u"), "ours, newer")
	root := instanceDir(g, "P2")
	mod := filepath.Join(root, "ModFolders", "HP2Coop")
	writeT(t, filepath.Join(mod, "System", "HGame.u"), "ours, old")
	writeT(t, filepath.Join(mod, "System", "CoopOld.u"), "ours, no longer built")
	writeT(t, filepath.Join(root, "Maps", "Adv1Willow.unr"), "map, old")
	writeT(t, filepath.Join(root, "Maps", "Mine.unr"), "mine")
	// (a link in the copy goes, what it shows stays)
	other := t.TempDir()
	writeT(t, filepath.Join(other, "readme.txt"), "elsewhere")
	writeT(t, filepath.Join(root, "System", "a.txt"), "a")
	writeT(t, filepath.Join(g, "System", "Help", "sub", "x.txt"), "x")
	writeT(t, filepath.Join(root, "System", "Help", "readme.txt"), "old help")
	if err := makeJunction(filepath.Join(root, "System", "Help", "sub"), other); err != nil {
		t.Fatal(err)
	}
	if err := tidyInstances(g); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(instanceDir(g, "P1")); err == nil {
		t.Error("P1 was not there, and is now")
	}
	for p, want := range map[string]string{
		filepath.Join(mod, "System", "HGame.u"):               "ours, newer",
		filepath.Join(root, "Maps", "Adv1Willow.unr"):         "map",
		filepath.Join(root, "Maps", "Mine.unr"):               "mine",
		filepath.Join(root, "System", "Help", "readme.txt"):   "help",
		filepath.Join(root, "System", "Help", "sub", "x.txt"): "x",
		filepath.Join(other, "readme.txt"):                    "elsewhere",
		filepath.Join(g, "Maps", "Adv1Willow.unr"):            "map",
		filepath.Join(modDir(g), "System", "HGame.u"):         "ours, newer",
	} {
		if got := readT(t, p); got != want {
			t.Errorf("%s: %q, want %q", p, got, want)
		}
	}
	if _, err := os.Readlink(mod); err != nil {
		t.Error("the mod folder is no link again")
	}
}

func TestCleanOldInstall(t *testing.T) {
	g := fakeM212(t)
	sys := filepath.Join(g, "System")
	writeT(t, filepath.Join(sys, "HGame.u"), "M212 with CoopManager")
	writeT(t, filepath.Join(sys, "HGame.u.bak-hp2coop"), "plain M212")
	writeT(t, filepath.Join(sys, extPkg+".u"), "ours")
	writeT(t, filepath.Join(sys, "HP2CoopLauncher-mod.stamp"), "x")
	writeT(t, filepath.Join(g, "HGame", "Classes", "CoopManager.uc"), "ours")
	writeT(t, filepath.Join(g, extPkg, "Classes", "CoopExt.uc"), "ours")
	writeT(t, filepath.Join(g, "M212Share", "Classes", "M212Bean.uc"), "M212's")
	cleanOldInstall(g)
	if readT(t, filepath.Join(sys, "HGame.u")) != "plain M212" {
		t.Fatal("HGame.u not restored")
	}
	for _, p := range []string{filepath.Join(sys, extPkg+".u"), filepath.Join(sys, "HP2CoopLauncher-mod.stamp"), filepath.Join(g, "HGame"), filepath.Join(g, extPkg)} {
		if _, err := os.Stat(p); err == nil {
			t.Fatalf("%s still there", p)
		}
	}
	if readT(t, filepath.Join(g, "M212Share", "Classes", "M212Bean.uc")) != "M212's" || readT(t, filepath.Join(sys, "HGame.u.bak-hp2coop")) != "plain M212" {
		t.Fatal("removed what is not ours")
	}

	// Without a plain backup the game's file stays as it is.
	writeT(t, filepath.Join(sys, "HGame.u"), "co-op CoopManager")
	writeT(t, filepath.Join(sys, "HGame.u.bak-hp2coop"), "also CoopManager")
	cleanOldInstall(g)
	if readT(t, filepath.Join(sys, "HGame.u")) != "co-op CoopManager" {
		t.Fatal("replaced HGame.u from a co-op backup")
	}
}

func TestRemoveEditPackages(t *testing.T) {
	p := filepath.Join(t.TempDir(), "HP.ini")
	writeT(t, p, "EditPackages=HGame\r\nEditPackages=M212Share\r\nEditPackages="+draconiaPkg+"\r\nEditPackages="+extPkg+"\r\n[X]\r\n")
	removeEditPackages(p, draconiaPkg, extPkg)
	if got := readT(t, p); got != "EditPackages=HGame\r\nEditPackages=M212Share\r\n[X]\r\n" {
		t.Fatalf("got %q", got)
	}
}

// Drives without junctions (exFAT, FAT): the instance gets copies that
// follow later changes of the game's files.
func TestEnsureInstanceCopiesWithoutLinks(t *testing.T) {
	forceCopies = true
	defer func() { forceCopies = false }()
	g := fakeM212(t)
	writeT(t, filepath.Join(modDir(g), "System", "HGame.u"), "ours")
	sys, err := ensureInstance(g, "P1", true)
	if err != nil {
		t.Fatal(err)
	}
	root := filepath.Dir(sys)
	for p, want := range map[string]string{
		filepath.Join(root, "Maps", "Adv1Willow.unr"):                     "map",
		filepath.Join(sys, "Help", "readme.txt"):                          "help",
		filepath.Join(sys, "HGame.u"):                                     "game HGame.u",
		filepath.Join(root, "ModFolders", "HP2Coop", "System", "HGame.u"): "ours",
	} {
		if readT(t, p) != want {
			t.Fatalf("%s: got %q", p, readT(t, p))
		}
		if l, err := os.Readlink(filepath.Dir(p)); err == nil {
			t.Fatalf("%s is a link to %s, want a copy", filepath.Dir(p), l)
		}
	}
	// A new build of the mod and a changed map reach the copies.
	writeT(t, filepath.Join(modDir(g), "System", "HGame.u"), "ours, newer")
	writeT(t, filepath.Join(g, "Maps", "Adv1Willow.unr"), "map, patched")
	if _, err := ensureInstance(g, "P1", true); err != nil {
		t.Fatal(err)
	}
	if readT(t, filepath.Join(root, "ModFolders", "HP2Coop", "System", "HGame.u")) != "ours, newer" ||
		readT(t, filepath.Join(root, "Maps", "Adv1Willow.unr")) != "map, patched" {
		t.Fatal("copies not brought up to date")
	}
	// The game's own files stay untouched.
	if readT(t, filepath.Join(g, "System", "HGame.u")) != "game HGame.u" {
		t.Fatal("game file changed")
	}
}

func TestMergeIniDefaults(t *testing.T) {
	oldDef := "[Engine.Input]\r\nA=StrafeLeft\r\nB=Jump\r\nC=Fire\r\n\r\n[Other]\r\nX=1\r\n"
	newDef := "[Engine.Input]\r\nA=StrafeLeft | Button bCarBoost\r\nB=Duck\r\nC=Fire\r\nD=Use\r\n\r\n[Other]\r\nX=1\r\n\r\n[New]\r\nY=2\r\n"
	user := "[Engine.Input]\r\nA=STRAFELEFT\r\nB=Walk\r\nC=Fire\r\n\r\n[Other]\r\nX=1\r\n"
	got := mergeIniDefaults(user, oldDef, newDef)
	want := "[Engine.Input]\r\nA=StrafeLeft | Button bCarBoost\r\nB=Walk\r\nC=Fire\r\nD=Use\r\n\r\n[Other]\r\nX=1\r\n\r\n[New]\r\nY=2\r\n"
	if got != want {
		t.Fatalf("got\n%q\nwant\n%q", got, want)
	}
	if again := mergeIniDefaults(got, oldDef, newDef); again != got {
		t.Fatalf("second merge changed it:\n%q", again)
	}
	if same := mergeIniDefaults(user, oldDef, oldDef); same != user {
		t.Fatal("no change in the defaults must leave User.ini alone")
	}
	// The player's own binding gets the new command added; a key they
	// switched off stays off.
	own := "[Engine.Input]\r\n;\tA=StrafeLeft\r\nRightMouse=BUTTON BBROOMACTION\r\n"
	o2 := "[Engine.Input]\r\nA=StrafeLeft\r\nRightMouse=jump | Button bBroomAction\r\n"
	n2 := "[Engine.Input]\r\nA=StrafeLeft | Button bCarBoost\r\nRightMouse=jump | Button bBroomAction | Button bCarBoost\r\n"
	want = "[Engine.Input]\r\n;\tA=StrafeLeft\r\nRightMouse=BUTTON BBROOMACTION | Button bCarBoost\r\n"
	if got := mergeIniDefaults(own, o2, n2); got != want {
		t.Fatalf("own binding:\n%q\nwant\n%q", got, want)
	}
}

// F5 and F9 save and load in co-op, but never over the player's own keys.
func TestQuickKeys(t *testing.T) {
	got := quickKeys("[Engine.Input]\r\nF4=\r\nF5=\r\nF9=Jump\r\n[Other]\r\nF5=\r\n")
	if want := "[Engine.Input]\r\nF4=\r\nF5=QuickSave\r\nF9=Jump\r\n[Other]\r\nF5=\r\n"; got != want {
		t.Fatalf("got %q", got)
	}
	// as the game writes its file: what is as in the defaults has a ";"
	if g := quickKeys("[Engine.Input]\r\n;\tF5=\r\n;\tF9=\r\n;\tUnknownF5=\r\nOEM_F5=\r\n"); g != "[Engine.Input]\r\nF5=QuickSave\r\nF9=QuickLoad\r\n;\tUnknownF5=\r\nOEM_F5=\r\n" {
		t.Errorf("the game's own file: %q", g)
	}
	if own := "[Engine.Input]\n;\tF5=\nF5=Jump\nF9=Duck\n"; quickKeys(own) != own {
		t.Error("a key in use is taken")
	}
	if quickKeys(got) != got {
		t.Fatal("changed twice")
	}
	if own := "[Engine.Input]\nF5=\nF6=QuickSave\n"; quickKeys(own) != own {
		t.Fatal("bound a second key")
	}
}
