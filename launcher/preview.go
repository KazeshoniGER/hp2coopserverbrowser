package main

import (
	"context"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"syscall"
	"time"
)

// Character previews: the models (.psk) and skin textures (.bmp) are exported
// once from the player's own HPModels.u with the game's UCC tool into
// %APPDATA%\HP2CoopLauncher\preview, so no game files ship with the launcher.
// The page renders the model with WebGL (web/viewer.js).

type previewCache struct {
	mu      sync.Mutex
	state   string // "" | "working" | "ready" | "failed"
	source  string // stamp of the HPModels.u that was exported
	running bool
}

var previews previewCache

func previewDir() string { return filepath.Join(settingsDir(), "preview") }

// stamp identifies a HPModels.u by path, size and time.
func modelsStamp(gameRoot string) (string, string) {
	p := filepath.Join(gameRoot, "System", "HPModels.u")
	fi, err := os.Stat(p)
	if err != nil {
		return "", ""
	}
	stamp := fmt.Sprintf("v2|%s|%d|%d", p, fi.Size(), fi.ModTime().Unix())
	for _, pkg := range extraPackages() {
		if fi, err := os.Stat(filepath.Join(gameRoot, "System", pkg+".u")); err == nil {
			stamp += fmt.Sprintf("|%s|%d|%d", pkg, fi.Size(), fi.ModTime().Unix())
		}
	}
	return p, stamp
}

// extraPackages lists model packages besides HPModels (built locally, e.g.
// HP2CoopDraconia) from characters.json.
func extraPackages() []string {
	seen := map[string]bool{}
	var out []string
	for _, c := range charDefs {
		if c.Package != "" && c.Package != "HPModels" && texNameRE.MatchString(c.Package) && !seen[c.Package] {
			seen[c.Package] = true
			out = append(out, c.Package)
		}
	}
	return out
}

// Ensure starts the export in the background if needed and returns the state.
func (pc *previewCache) Ensure(gameRoot string) string {
	pc.mu.Lock()
	defer pc.mu.Unlock()
	if !isGameRoot(gameRoot) {
		return ""
	}
	_, stamp := modelsStamp(gameRoot)
	if stamp == "" {
		return "failed"
	}
	if pc.state == "ready" && pc.source == stamp {
		return "ready"
	}
	if pc.running {
		return "working"
	}
	if b, err := os.ReadFile(filepath.Join(previewDir(), "stamp.txt")); err == nil && string(b) == stamp {
		pc.state, pc.source = "ready", stamp
		return "ready"
	}
	if pc.state == "failed" && pc.source == stamp {
		return "failed"
	}
	pc.running, pc.state, pc.source = true, "working", stamp
	go pc.export(gameRoot, stamp)
	return "working"
}

func (pc *previewCache) export(gameRoot, stamp string) {
	err := exportTextures(gameRoot)
	pc.mu.Lock()
	defer pc.mu.Unlock()
	pc.running = false
	if err != nil {
		log.Printf("preview export failed: %v", err)
		pc.state = "failed"
		return
	}
	_ = os.WriteFile(filepath.Join(previewDir(), "stamp.txt"), []byte(stamp), 0o600)
	pc.state = "ready"
}

func exportTextures(gameRoot string) error {
	dir := previewDir()
	_ = os.RemoveAll(dir)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	sys := filepath.Join(gameRoot, "System")
	ucc := filepath.Join(sys, "UCC.exe")
	if _, err := os.Stat(ucc); err != nil {
		return fmt.Errorf("UCC.exe not found (is M212 installed?)")
	}
	if err := runUCC(sys, ucc, "batchexport", "HPModels.u", "texture", "bmp", dir); err != nil {
		return err
	}
	meshDir := filepath.Join(dir, "mesh")
	if err := os.MkdirAll(meshDir, 0o700); err != nil {
		return err
	}
	if err := runUCC(sys, ucc, "batchexport", "HPModels.u", "skeletalmesh", "psk", meshDir); err != nil {
		return err
	}
	for _, pkg := range extraPackages() {
		if _, err := os.Stat(filepath.Join(sys, pkg+".u")); err != nil {
			continue // not built on this PC
		}
		if err := runUCC(sys, ucc, "batchexport", pkg+".u", "texture", "bmp", dir); err != nil {
			log.Printf("preview: %s textures: %v", pkg, err)
		}
		if err := runUCC(sys, ucc, "batchexport", pkg+".u", "skeletalmesh", "psk", meshDir); err != nil {
			log.Printf("preview: %s models: %v", pkg, err)
		}
	}
	return nil
}

func runUCC(sys, ucc string, args ...string) error {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, ucc, args...)
	cmd.Dir = sys
	// UCC asks for admin rights it does not need here: run it with the
	// user's normal rights, without a console window.
	cmd.Env = append(os.Environ(), "__COMPAT_LAYER=RunAsInvoker")
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000}
	out, err := cmd.CombinedOutput()
	if err != nil {
		return fmt.Errorf("%v: %s", err, lastLine(string(out)))
	}
	return nil
}

func lastLine(s string) string {
	s = strings.TrimSpace(s)
	if i := strings.LastIndexByte(s, '\n'); i >= 0 {
		return s[i+1:]
	}
	return s
}

var texNameRE = regexp.MustCompile(`^[A-Za-z0-9_]{1,80}$`)

// previewImages lists the exported textures of a character (Tex0, Tex1, ...).
func previewImages(id string) []string {
	prefix := previewPrefix(id)
	if prefix == "" {
		return nil
	}
	matches, _ := filepath.Glob(filepath.Join(previewDir(), "Skins", prefix+"Tex*.bmp"))
	var names []string
	for _, m := range matches {
		n := strings.TrimSuffix(filepath.Base(m), ".bmp")
		// Only <prefix>Tex<digits>, not e.g. skharry_bottleTex0 for skharry.
		if rest := strings.TrimPrefix(n, prefix+"Tex"); rest != "" && strings.Trim(rest, "0123456789") == "" {
			names = append(names, n)
		}
	}
	sort.Strings(names)
	return names
}

// previewMesh returns the model name of a character if its .psk was exported.
func previewMesh(id string) string {
	base, _, ok := splitCharID(id)
	c := findChar(base)
	if !ok || c == nil {
		return ""
	}
	if _, err := os.Stat(filepath.Join(previewDir(), "mesh", c.Mesh+".psk")); err != nil {
		return ""
	}
	return c.Mesh
}

// servePreview serves /preview/<name>.bmp (textures) and
// /preview/mesh/<name>.psk (models) from the cache, nothing else.
func servePreview(w http.ResponseWriter, r *http.Request) {
	rel := strings.TrimPrefix(r.URL.Path, "/preview/")
	sub, ext, ctype := "Skins", ".bmp", "image/bmp"
	if strings.HasPrefix(rel, "mesh/") {
		rel = strings.TrimPrefix(rel, "mesh/")
		sub, ext, ctype = "mesh", ".psk", "application/octet-stream"
	}
	if !strings.HasSuffix(rel, ext) {
		http.NotFound(w, r)
		return
	}
	name := strings.TrimSuffix(rel, ext)
	if r.Method != http.MethodGet || !texNameRE.MatchString(name) {
		http.NotFound(w, r)
		return
	}
	f, err := os.Open(filepath.Join(previewDir(), sub, name+ext))
	if err != nil {
		http.NotFound(w, r)
		return
	}
	defer f.Close()
	fi, err := f.Stat()
	if err != nil || fi.Size() > 8<<20 {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", ctype)
	w.Header().Set("Cache-Control", "max-age=3600")
	http.ServeContent(w, r, "", fi.ModTime(), f)
}
