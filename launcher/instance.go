package main

import (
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
	return isOurPackage(name) && !strings.EqualFold(name, "HGame.u")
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
	if err := ensureIniFiles(base, sys, name); err != nil {
		return "", err
	}
	if withMod {
		if err := os.MkdirAll(filepath.Join(modDir(gameRoot), "System"), 0o755); err != nil {
			return "", err
		}
		if err := os.MkdirAll(filepath.Join(root, "ModFolders"), 0o755); err != nil {
			return "", err
		}
		if err := ensureDirLink(filepath.Join(root, "ModFolders", "HP2Coop"), modDir(gameRoot), links); err != nil {
			return "", err
		}
	}
	return sys, nil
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
// place is left alone (never delete what we did not make).
func ensureJunction(link, target string) error {
	if got, err := os.Readlink(link); err == nil {
		if strings.EqualFold(filepath.Clean(strings.TrimPrefix(got, `\??\`)), filepath.Clean(target)) {
			return nil
		}
		if err := os.Remove(link); err != nil {
			return err
		}
	} else if _, err := os.Lstat(link); err == nil {
		log.Printf("instance: %s is a folder of its own, not linking it", link)
		return nil
	}
	return makeJunction(link, target)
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
