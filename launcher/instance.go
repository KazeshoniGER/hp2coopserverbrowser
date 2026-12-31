package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log"
	"os"
	"path/filepath"
	"strings"
	"time"

	"golang.org/x/sys/windows"
)

// The launcher never writes into the game's own folders. Everything it
// needs lives under <game>\HP2CoopLauncher:
//
//	P1, P2   the co-op instances the games run from (host and joining
//	         player): links to the game's folders and System files, own
//	         settings files, and ModFolders\HP2Coop: M212's mod folder,
//	         which puts our HGame.u in front of the game's own.
//	Build    the instance the mod is compiled in (with its sources).
//	Mod      the built packages; the instances' mod folders point here.
//
// Deleting HP2CoopLauncher removes the co-op completely; single player
// stays plain M212.
const launcherDirName = "HP2CoopLauncher"

func launcherDir(gameRoot string) string { return filepath.Join(gameRoot, launcherDirName) }

func instanceDir(gameRoot, name string) string {
	return filepath.Join(launcherDir(gameRoot), name)
}

// modDir holds the built packages (System\) and the build stamp.
func modDir(gameRoot string) string { return filepath.Join(launcherDir(gameRoot), "Mod") }

// contentDirs: the game's folders an instance reads through links.
var contentDirs = []string{"Animations", "Help", "M212Share", "Maps", "Music", "Shaders", "Sounds", "Textures"}

// ownFile: files an instance keeps for itself and never links to the
// game's copy (writing to a link would change the game's file).
func ownFile(name string) bool {
	low := strings.ToLower(name)
	ext := filepath.Ext(low)
	switch {
	case ext == ".ini", ext == ".log", ext == ".stamp", ext == ".prev", strings.Contains(low, ".bak"):
		return true
	case strings.HasPrefix(low, strings.ToLower(gameTextPkg)+"."):
		return true // our texts (HP2Coop.int, ...)
	}
	return isKeyList(name) || isOurPackage(name) && !strings.EqualFold(name, "HGame.u")
}

// ensureInstance creates or updates the instance name and returns its
// System folder. withMod: the instance loads our packages (a game
// instance); the build instance does not, it compiles them.
func ensureInstance(gameRoot, name string, withMod bool) (string, error) {
	base := filepath.Join(gameRoot, "System")
	root := instanceDir(gameRoot, name)
	sys := filepath.Join(root, "System")
	if err := os.MkdirAll(sys, 0o755); err != nil {
		return "", fmt.Errorf("%s: %w", root, err)
	}
	links := linksWork(root)
	for _, d := range contentDirs {
		src := filepath.Join(gameRoot, d)
		if fi, err := os.Stat(src); err != nil || !fi.IsDir() {
			continue
		}
		if err := ensureDirLink(filepath.Join(root, d), src, links); err != nil {
			return "", err
		}
	}
	if err := syncSystem(base, sys, links); err != nil {
		return "", err
	}
	if err := addKeyRows(base, sys); err != nil {
		return "", err
	}
	if err := ensureIniFiles(base, sys, name); err != nil {
		return "", err
	}
	if err := refreshDefaults(base, sys); err != nil {
		return "", err
	}
	if err := bindQuickKeys(filepath.Join(sys, "User.ini")); err != nil {
		return "", err
	}
	if withMod {
		if err := os.MkdirAll(filepath.Join(modDir(gameRoot), "System"), 0o755); err != nil {
			return "", err
		}
		if err := os.MkdirAll(filepath.Join(root, "ModFolders"), 0o755); err != nil {
			return "", err
		}
		mod := filepath.Join(root, "ModFolders", "HP2Coop")
		if _, err := os.Readlink(mod); err != nil && links {
			// a copied game folder: an old build in place of the link, all ours
			if err := os.RemoveAll(mod); err != nil {
				return "", fmt.Errorf("%s is in use (close the game): %w", mod, err)
			}
		}
		if err := ensureDirLink(mod, modDir(gameRoot), links); err != nil {
			return "", err
		}
	}
	return sys, nil
}

// tidyInstances brings the game instances that exist up to date, before a
// new build: nothing old is left for a game to start with.
func tidyInstances(gameRoot string) error {
	for _, p := range []string{"P1", "P2"} {
		if _, err := os.Stat(instanceDir(gameRoot, p)); err != nil {
			continue
		}
		if _, err := ensureInstance(gameRoot, p, true); err != nil {
			return err
		}
	}
	return nil
}

// syncSystem links every file of the game's System folder into sys (a
// copy where the drive has no hard links) and replaces links that an
// update of the game or M212 left pointing at an old file. Sub folders
// become junctions (copies too without links). The instance's own files
// stay.
func syncSystem(base, sys string, links bool) error {
	ents, err := os.ReadDir(base)
	if err != nil {
		return err
	}
	for _, e := range ents {
		src := filepath.Join(base, e.Name())
		dst := filepath.Join(sys, e.Name())
		if e.IsDir() {
			if err := ensureDirLink(dst, src, links); err != nil {
				return err
			}
			continue
		}
		if ownFile(e.Name()) {
			if err := unlinkOwn(src, dst); err != nil {
				return err
			}
			if err := copyIniOnce(e.Name(), src, dst); err != nil {
				return err
			}
			continue
		}
		if err := ensureLinked(src, dst, links); err != nil {
			return err
		}
	}
	return nil
}

// copyIniOnce: the game's other settings files (DefUser.ini, ...) are
// needed too; the instance gets copies of its own, so writing them never
// reaches the game's. Default, Game and User.ini: see ensureIniFiles.
func copyIniOnce(name, src, dst string) error {
	switch strings.ToLower(name) {
	case "default.ini", "game.ini", "user.ini":
		return nil
	}
	if !strings.EqualFold(filepath.Ext(name), ".ini") {
		return nil
	}
	if _, err := os.Stat(dst); err == nil {
		return nil
	}
	return copyPlain(src, dst)
}

// ensureLinked makes dst the same file as src: a hard link, or a copy
// with the same size and time.
func ensureLinked(src, dst string, links bool) error {
	si, err := os.Stat(src)
	if err != nil {
		return err
	}
	if di, err := os.Stat(dst); err == nil {
		if os.SameFile(si, di) || (di.Size() == si.Size() && sameTime(di.ModTime(), si.ModTime())) {
			return nil
		}
		if err := os.Remove(dst); err != nil {
			return fmt.Errorf("%s is in use (close the game): %w", dst, err)
		}
	}
	if links && os.Link(src, dst) == nil {
		return nil
	}
	if err := copyPlain(src, dst); err != nil {
		return err
	}
	return os.Chtimes(dst, si.ModTime(), si.ModTime())
}

// unlinkOwn: an own file must not be a link to the game's file (an older
// setup made them so): it becomes a copy of its own.
func unlinkOwn(src, dst string) error {
	si, err1 := os.Stat(src)
	di, err2 := os.Stat(dst)
	if err1 != nil || err2 != nil || !os.SameFile(si, di) {
		return nil
	}
	tmp := dst + ".tmp"
	if err := copyPlain(dst, tmp); err != nil {
		return err
	}
	if err := os.Remove(dst); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return os.Rename(tmp, dst)
}

// copyPlain copies a file of any size.
func copyPlain(src, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.Create(dst)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		_ = os.Remove(dst)
		return err
	}
	return out.Close()
}

// ensureIniFiles gives a new instance its settings: the game's Default.ini
// with its own user folder (Documents\HP2Coop-<name>: settings, saves and
// log), windowed so two games fit on one screen; User.ini with the
// player's key bindings. Existing files stay (the launcher adjusts them
// before each start).
func ensureIniFiles(base, sys, name string) error {
	def := filepath.Join(sys, "Default.ini")
	if _, err := os.Stat(def); errors.Is(err, os.ErrNotExist) {
		b, err := os.ReadFile(filepath.Join(base, "Default.ini"))
		if err != nil {
			return err
		}
		if err := os.WriteFile(def, []byte(instanceDefaultIni(string(b), name)), 0o644); err != nil {
			return err
		}
	}
	game := filepath.Join(sys, "Game.ini")
	if _, err := os.Stat(game); errors.Is(err, os.ErrNotExist) {
		if err := copyPlain(def, game); err != nil {
			return err
		}
	}
	user := filepath.Join(sys, "User.ini")
	if _, err := os.Stat(user); errors.Is(err, os.ErrNotExist) {
		src := filepath.Join(base, "User.ini")
		if _, err := os.Stat(src); err != nil {
			src = filepath.Join(base, "DefUser.ini")
		}
		if err := copyPlain(src, user); err != nil {
			return err
		}
	}
	return nil
}

// instanceSettings: what an instance's Default.ini sets differently from
// the game's (the co-op mod's own instances use the same).
var instanceSettings = map[string]string{
	"windowedviewportx":               "960",
	"windowedviewporty":               "540",
	"fullscreenviewportx":             "960",
	"fullscreenviewporty":             "540",
	"startupfullscreen":               "False",
	"borderlessfullscreen":            "False",
	"centerborderlesswindow":          "False",
	"usefullscreencursorinborderless": "False",
	"capturemouse":                    "False",
}

func instanceDefaultIni(text, name string) string {
	lines := strings.Split(strings.ReplaceAll(text, "\r\n", "\n"), "\n")
	for i, ln := range lines {
		t := strings.TrimSpace(ln)
		k, _, ok := strings.Cut(t, "=")
		if !ok || strings.HasPrefix(t, ";") {
			continue
		}
		key := strings.ToLower(strings.TrimSpace(k))
		switch {
		case key == "userfolder":
			lines[i] = "UserFolder=HP2Coop-" + name
		case instanceSettings[key] != "":
			lines[i] = strings.TrimSpace(k) + "=" + instanceSettings[key]
		}
	}
	return strings.Join(lines, "\r\n")
}

// sameTime: exFAT and FAT keep file times less exactly than NTFS (FAT in
// 2 s steps), so a copy's time is only close to the original's.
func sameTime(a, b time.Time) bool {
	d := a.Sub(b)
	return d < 2*time.Second && d > -2*time.Second
}

// ---- folders: junctions, or copies where the drive has none ----------------

// linksWork: whether the drive of dir has junctions and hard links. NTFS
// has; exFAT and FAT (USB drives, some external disks) do not. There the
// instances get copies of the game's folders instead (about 1 GB each).
func linksWork(dir string) bool {
	if forceCopies {
		return false
	}
	abs, err := filepath.Abs(dir)
	if err != nil {
		return true
	}
	root, err := windows.UTF16PtrFromString(filepath.VolumeName(abs) + `\`)
	if err != nil {
		return true
	}
	var flags uint32
	fsName := make([]uint16, 32)
	if err := windows.GetVolumeInformation(root, nil, 0, nil, nil, &flags, &fsName[0], uint32(len(fsName))); err != nil {
		return true // unknown: try links, they report their own error
	}
	if flags&windows.FILE_SUPPORTS_REPARSE_POINTS == 0 {
		log.Printf("instance: %s is %s (no junctions), the instances get copies", abs, windows.UTF16ToString(fsName))
		return false
	}
	return true
}

// forceCopies: tests take the copy way on an NTFS drive.
var forceCopies bool

// ensureDirLink makes link show target's files: a junction, or without
// links a copy that is brought up to date (changed and new files; files
// that left the target stay, the game only reads files it knows).
func ensureDirLink(link, target string, links bool) error {
	if links {
		return ensureJunction(link, target)
	}
	return filepath.WalkDir(target, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(target, p)
		if err != nil {
			return err
		}
		dst := filepath.Join(link, rel)
		if d.IsDir() {
			return os.MkdirAll(dst, 0o755)
		}
		return ensureLinked(p, dst, false)
	})
}

// ---- junctions -------------------------------------------------------------

// ensureJunction makes link a junction to target. A real folder in its
// place comes from a game folder that was copied to another drive or PC: the
// copy has the files instead of the link, and they stay as old as the copy
// (a guest played an old version of the mod that way). Its files that the
// target has, too, make way for the link. With files of the player's own in it
// the folder stays, and the others are brought up to date.
func ensureJunction(link, target string) error {
	if got, err := os.Readlink(link); err == nil {
		if strings.EqualFold(filepath.Clean(strings.TrimPrefix(got, `\??\`)), filepath.Clean(target)) {
			return nil
		}
		if err := os.Remove(link); err != nil {
			return err
		}
	} else if _, err := os.Lstat(link); err == nil {
		empty, err := clearCopy(link, target)
		if err != nil {
			return err
		}
		if !empty {
			log.Printf("instance: %s has files of its own, it stays a copy", link)
			return ensureDirLink(link, target, false)
		}
		log.Printf("instance: %s was a copy, now a link", link)
	}
	return makeJunction(link, target)
}

// clearCopy removes from the folder dir, a copy of target, every file target
// has as well, and the folders that are empty then. Links in it are removed,
// never followed. True: dir is gone.
func clearCopy(dir, target string) (bool, error) {
	ents, err := os.ReadDir(dir)
	if err != nil {
		return false, err
	}
	left := false
	for _, e := range ents {
		p, q := filepath.Join(dir, e.Name()), filepath.Join(target, e.Name())
		fi, err := os.Stat(q)
		if err != nil {
			left = true
			continue
		}
		if e.IsDir() && fi.IsDir() {
			empty, err := clearCopy(p, q)
			if err != nil {
				return false, err
			}
			left = left || !empty
			continue
		}
		if e.IsDir() || (e.Type().IsRegular() && fi.IsDir()) {
			left = true
			continue
		}
		if err := os.Remove(p); err != nil {
			return false, fmt.Errorf("%s is in use (close the game): %w", p, err)
		}
	}
	if left {
		return false, nil
	}
	return true, os.Remove(dir)
}

// makeJunction creates a directory junction (no admin rights needed,
// unlike a symbolic link).
func makeJunction(link, target string) error {
	abs, err := filepath.Abs(target)
	if err != nil {
		return err
	}
	if err := os.Mkdir(link, 0o755); err != nil {
		return err
	}
	ok := false
	defer func() {
		if !ok {
			_ = os.Remove(link)
		}
	}()
	p, err := windows.UTF16PtrFromString(link)
	if err != nil {
		return err
	}
	h, err := windows.CreateFile(p, windows.GENERIC_WRITE, 0, nil, windows.OPEN_EXISTING,
		windows.FILE_FLAG_OPEN_REPARSE_POINT|windows.FILE_FLAG_BACKUP_SEMANTICS, 0)
	if err != nil {
		return fmt.Errorf("junction %s: %w", link, err)
	}
	defer windows.CloseHandle(h)

	sub, _ := windows.UTF16FromString(`\??\` + abs) // with the trailing 0
	prt, _ := windows.UTF16FromString(abs)
	path := append(sub, prt...)
	// REPARSE_DATA_BUFFER, mount point variant.
	buf := make([]byte, 16+len(path)*2)
	put16 := func(off int, v int) { buf[off], buf[off+1] = byte(v), byte(v>>8) }
	tag := uint32(windows.IO_REPARSE_TAG_MOUNT_POINT)
	buf[0], buf[1], buf[2], buf[3] = byte(tag), byte(tag>>8), byte(tag>>16), byte(tag>>24)
	put16(4, 8+len(path)*2)   // ReparseDataLength
	put16(8, 0)               // SubstituteNameOffset
	put16(10, (len(sub)-1)*2) // SubstituteNameLength (no 0)
	put16(12, len(sub)*2)     // PrintNameOffset
	put16(14, (len(prt)-1)*2) // PrintNameLength
	for i, c := range path {
		put16(16+i*2, int(c))
	}
	var n uint32
	if err := windows.DeviceIoControl(h, windows.FSCTL_SET_REPARSE_POINT, &buf[0], uint32(len(buf)), nil, 0, &n, nil); err != nil {
		return fmt.Errorf("junction %s: %w", link, err)
	}
	ok = true
	return nil
}

// ---- cleaning up older setups ----------------------------------------------

// cleanOldInstall undoes what older launcher versions and the co-op mod's
// installer changed in the game's own folders: the game's HGame.u goes
// back to plain M212 (from the backup the co-op installer made), our
// packages, sources and the editor entries for them go. Safe to call
// again: it only acts on what it recognises as ours.
func cleanOldInstall(gameRoot string) {
	sys := filepath.Join(gameRoot, "System")
	restoreGameHGame(sys)
	for _, n := range []string{draconiaPkg + ".u", extPkg + ".u", "HP2CoopLauncher-mod.stamp", "HGame.u.prev"} {
		if err := os.Remove(filepath.Join(sys, n)); err == nil {
			log.Printf("cleanup: removed %s from the game's System folder", n)
		}
	}
	for _, d := range []string{draconiaPkg, extPkg} {
		p := filepath.Join(gameRoot, d)
		if _, err := os.Stat(filepath.Join(p, "Classes")); err == nil {
			if os.RemoveAll(p) == nil {
				log.Printf("cleanup: removed the sources %s", p)
			}
		}
	}
	// M212 has no HGame sources: a HGame folder with our classes is ours.
	if _, err := os.Stat(filepath.Join(gameRoot, "HGame", "Classes", "CoopManager.uc")); err == nil {
		if os.RemoveAll(filepath.Join(gameRoot, "HGame")) == nil {
			log.Printf("cleanup: removed the generated HGame sources")
		}
	}
	if ini, err := m212UserIni(gameRoot); err == nil {
		removeEditPackages(ini, draconiaPkg, extPkg)
	}
}

// restoreGameHGame puts the plain HGame.u back if the game's one is a co-op
// build and a plain backup exists. Not while the game uses it.
func restoreGameHGame(sys string) {
	cur := filepath.Join(sys, "HGame.u")
	if !hasCoopClasses(cur) {
		return
	}
	for _, n := range []string{"HGame.u.bak-hp2coop", "HGame.u.bak-hp2coop-launcher"} {
		bak := filepath.Join(sys, n)
		if _, err := os.Stat(bak); err != nil || hasCoopClasses(bak) {
			continue
		}
		tmp := cur + ".restore"
		if err := copyPlain(bak, tmp); err != nil {
			log.Printf("cleanup: could not restore HGame.u: %v", err)
			return
		}
		old := cur + ".coop-old"
		_ = os.Remove(old)
		if err := os.Rename(cur, old); err != nil {
			_ = os.Remove(tmp)
			log.Printf("cleanup: HGame.u is in use, restoring it later")
			return
		}
		if err := os.Rename(tmp, cur); err != nil {
			_ = os.Rename(old, cur)
			log.Printf("cleanup: could not restore HGame.u: %v", err)
			return
		}
		_ = os.Remove(old)
		if fi, err := os.Stat(bak); err == nil {
			_ = os.Chtimes(cur, fi.ModTime(), fi.ModTime())
		}
		log.Printf("cleanup: the game's HGame.u is plain M212 again (from %s)", n)
		return
	}
}

func hasCoopClasses(p string) bool {
	b, err := os.ReadFile(p)
	return err == nil && strings.Contains(string(b), "CoopManager")
}

func removeEditPackages(ini string, pkgs ...string) {
	b, err := os.ReadFile(ini)
	if err != nil {
		return
	}
	lines := strings.SplitAfter(string(b), "\n")
	out := lines[:0]
	removed := false
	for _, ln := range lines {
		t := strings.TrimSpace(ln)
		drop := false
		for _, p := range pkgs {
			if strings.EqualFold(t, "EditPackages="+p) {
				drop = true
			}
		}
		if drop {
			removed = true
			continue
		}
		out = append(out, ln)
	}
	if removed {
		if err := os.WriteFile(ini, []byte(strings.Join(out, "")), 0o644); err == nil {
			log.Printf("cleanup: removed our editor packages from %s", ini)
		}
	}
}

// refreshDefaults brings the instance's copies of the game's default
// settings up to date when a mod changed them (the Extended Mod adds keys,
// such as the flying car's speed boost, and new chapter states):
// FrontEnd.ini is taken over, and in User.ini every key the new DefUser.ini
// changed is set to its new value unless the player had changed that key.
func refreshDefaults(base, sys string) error {
	if err := refreshCopy(filepath.Join(base, "FrontEnd.ini"), filepath.Join(sys, "FrontEnd.ini")); err != nil {
		return err
	}
	src, own := filepath.Join(base, "DefUser.ini"), filepath.Join(sys, "DefUser.ini")
	newDef, err := os.ReadFile(src)
	if err != nil {
		return nil
	}
	oldDef, err := os.ReadFile(own)
	if err != nil || bytes.Equal(oldDef, newDef) {
		return nil
	}
	user := filepath.Join(sys, "User.ini")
	if cur, err := os.ReadFile(user); err == nil {
		merged := mergeIniDefaults(string(cur), string(oldDef), string(newDef))
		if merged != string(cur) {
			if err := os.WriteFile(user, []byte(merged), 0o644); err != nil {
				return err
			}
			log.Printf("instance %s: User.ini takes the game's new default keys", filepath.Base(filepath.Dir(sys)))
		}
	}
	return os.WriteFile(own, newDef, 0o644)
}

// refreshCopy replaces dst by a copy of src when they differ.
func refreshCopy(src, dst string) error {
	b, err := os.ReadFile(src)
	if err != nil {
		return nil
	}
	if old, err := os.ReadFile(dst); err == nil && bytes.Equal(old, b) {
		return nil
	}
	return os.WriteFile(dst, b, 0o644)
}

// bindQuickKeys puts quick save on F5 and quick load on F9, where the player
// uses neither key nor has the command elsewhere. The game leaves both empty,
// and writes what is as in its defaults with a ";" before it (";\tF5=").
func bindQuickKeys(user string) error {
	b, err := os.ReadFile(user)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	text := quickKeys(string(b))
	if text == string(b) {
		return nil
	}
	return os.WriteFile(user, []byte(text), 0o644)
}

func quickKeys(text string) string {
	want := map[string]string{"f5": "QuickSave", "f9": "QuickLoad"}
	for ik, v := range iniValues(text) {
		if ik.section != "engine.input" {
			continue
		}
		if strings.TrimSpace(v) != "" {
			delete(want, ik.key)
		}
		for key, cmd := range want {
			for _, c := range commands(v) {
				if strings.EqualFold(c, cmd) {
					delete(want, key)
				}
			}
		}
	}
	lines, nl := iniLines(text)
	sec := ""
	for i, l := range lines {
		if s, ok := iniSection(l); ok {
			sec = s
			continue
		}
		k, v, _, ok := iniEntry(l)
		if !ok || sec != "engine.input" || strings.TrimSpace(v) != "" {
			continue
		}
		if cmd := want[strings.ToLower(k)]; cmd != "" {
			lines[i] = k + "=" + cmd
			delete(want, strings.ToLower(k))
		}
	}
	return strings.Join(lines, nl)
}

type iniKey struct{ section, key string }

// iniLines splits a settings text into lines; nl is its line break.
func iniLines(text string) (lines []string, nl string) {
	nl = "\n"
	if strings.Contains(text, "\r\n") {
		nl = "\r\n"
	}
	return strings.Split(strings.ReplaceAll(text, "\r\n", "\n"), "\n"), nl
}

// iniSection: the section a "[Name]" line opens (lower case), or "".
func iniSection(l string) (string, bool) {
	l = strings.TrimSpace(l)
	if strings.HasPrefix(l, "[") && strings.HasSuffix(l, "]") {
		return strings.ToLower(l[1 : len(l)-1]), true
	}
	return "", false
}

// iniEntry: the key and value of a "key=value" line; commented tells a
// line the player switched off (";\tA=StrafeLeft").
func iniEntry(l string) (key, value string, commented, ok bool) {
	l = strings.TrimSpace(l)
	if strings.HasPrefix(l, ";") {
		l, commented = strings.TrimSpace(l[1:]), true
	}
	k, v, found := strings.Cut(l, "=")
	k = strings.TrimSpace(k)
	if !found || k == "" || strings.ContainsAny(k, " \t;[") {
		return "", "", false, false
	}
	return k, v, commented, true
}

// iniValues reads the active "key=value" lines by section (the first value
// of a key counts).
func iniValues(text string) map[iniKey]string {
	out := map[iniKey]string{}
	lines, _ := iniLines(text)
	sec := ""
	for _, l := range lines {
		if s, ok := iniSection(l); ok {
			sec = s
			continue
		}
		if k, v, commented, ok := iniEntry(l); ok && !commented {
			ik := iniKey{sec, strings.ToLower(k)}
			if _, seen := out[ik]; !seen {
				out[ik] = v
			}
		}
	}
	return out
}

// commands splits a key binding into its commands ("Jump | Button bX"),
// in lower case for comparing.
func commands(v string) []string {
	var out []string
	for _, c := range strings.Split(v, "|") {
		if c = strings.Join(strings.Fields(strings.ToLower(c)), " "); c != "" {
			out = append(out, c)
		}
	}
	return out
}

func sameCommands(a, b string) bool {
	return strings.Join(commands(a), "|") == strings.Join(commands(b), "|")
}

// mergeIniDefaults applies to user what changed from oldDef to newDef:
//   - a key the player still has at the old default gets the new value;
//   - a key whose new default only adds commands (the Extended Mod's
//     "| Button bCarBoost") gets those commands added to the player's own
//     binding;
//   - a key the player does not have is added, unless they switched it off;
//   - anything else the player changed stays.
func mergeIniDefaults(user, oldDef, newDef string) string {
	oldV, newV := iniValues(oldDef), iniValues(newDef)
	set := map[iniKey]string{} // the new line for a key the player has
	var add []iniKey           // keys to add, in newDef's order
	addVal := map[iniKey]string{}
	seen := map[iniKey]bool{}
	userKeys := map[iniKey]bool{}
	{
		lines, _ := iniLines(user)
		sec := ""
		for _, l := range lines {
			if s, ok := iniSection(l); ok {
				sec = s
			} else if k, _, _, ok := iniEntry(l); ok {
				userKeys[iniKey{sec, strings.ToLower(k)}] = true
			}
		}
	}
	cur := iniValues(user)
	lines, _ := iniLines(newDef)
	sec := ""
	for _, l := range lines {
		if s, ok := iniSection(l); ok {
			sec = s
			continue
		}
		k, _, commented, ok := iniEntry(l)
		if !ok || commented {
			continue
		}
		ik := iniKey{sec, strings.ToLower(k)}
		if seen[ik] {
			continue
		}
		seen[ik] = true
		nv := newV[ik]
		ov, hadOld := oldV[ik]
		if hadOld && sameCommands(nv, ov) {
			continue
		}
		cv, has := cur[ik]
		switch {
		case !has && !userKeys[ik]:
			add = append(add, ik)
			addVal[ik] = k + "=" + nv
		case !has: // switched off by the player
		case sameCommands(cv, nv):
		case hadOld && sameCommands(cv, ov):
			set[ik] = k + "=" + nv
		case hadOld:
			// Only commands added to the default are added to the
			// player's binding; nothing of theirs is removed.
			oc, nc, uc := commands(ov), commands(nv), commands(cv)
			if len(nc) <= len(oc) || strings.Join(nc[:len(oc)], "|") != strings.Join(oc, "|") {
				continue
			}
			parts := strings.Split(nv, "|")
			v := strings.TrimRight(cv, " \t")
			changed := false
			for i, c := range nc[len(oc):] {
				if !containsStr(uc, c) {
					v += " | " + strings.TrimSpace(parts[len(oc)+i])
					changed = true
				}
			}
			if changed {
				set[ik] = k + "=" + v
			}
		}
	}
	if len(set) == 0 && len(add) == 0 {
		return user
	}
	ulines, nl := iniLines(user)
	var out []string
	sec = ""
	done := map[iniKey]bool{}
	endSection := func() {
		// new keys of the section go before its closing blank lines
		end := len(out)
		for end > 0 && strings.TrimSpace(out[end-1]) == "" {
			end--
		}
		tail := append([]string{}, out[end:]...)
		out = out[:end]
		for _, ik := range add {
			if ik.section == sec && !done[ik] {
				out = append(out, addVal[ik])
				done[ik] = true
			}
		}
		out = append(out, tail...)
	}
	sections := map[string]bool{"": true}
	for _, l := range ulines {
		if s, ok := iniSection(l); ok {
			endSection()
			sec = s
			sections[s] = true
			out = append(out, l)
			continue
		}
		if k, _, commented, ok := iniEntry(l); ok && !commented {
			ik := iniKey{sec, strings.ToLower(k)}
			if v, ok := set[ik]; ok && !done[ik] {
				out = append(out, v)
				done[ik] = true
				continue
			}
		}
		out = append(out, l)
	}
	endSection()
	for len(out) > 0 && strings.TrimSpace(out[len(out)-1]) == "" {
		out = out[:len(out)-1]
	}
	var newSecs []string
	for _, ik := range add {
		if !done[ik] && !containsStr(newSecs, ik.section) {
			newSecs = append(newSecs, ik.section)
		}
	}
	for _, s := range newSecs {
		out = append(out, "", "["+sectionName(newDef, s)+"]")
		for _, ik := range add {
			if ik.section == s && !done[ik] {
				out = append(out, addVal[ik])
				done[ik] = true
			}
		}
	}
	if strings.HasSuffix(user, "\n") {
		out = append(out, "")
	}
	return strings.Join(out, nl)
}

func containsStr(list []string, s string) bool {
	for _, x := range list {
		if x == s {
			return true
		}
	}
	return false
}

// sectionName: the section's name as text writes it.
func sectionName(text, lower string) string {
	lines, _ := iniLines(text)
	for _, l := range lines {
		if s, ok := iniSection(l); ok && s == lower {
			l = strings.TrimSpace(l)
			return l[1 : len(l)-1]
		}
	}
	return lower
}
