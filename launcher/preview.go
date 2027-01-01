package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"io"
	"io/fs"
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

// buildFolder is held by whoever works in the build instance: the mod build or
// the export of the models. The export puts the game's own HGame.u there; if
// that happens under a running build, the compiler never ends.
var buildFolder sync.Mutex

func previewDir() string { return filepath.Join(settingsDir(), "preview") }

// stamp identifies a HPModels.u by path, size and time.
func modelsStamp(gameRoot string) (string, string) {
	p := filepath.Join(gameRoot, "System", "HPModels.u")
	fi, err := os.Stat(p)
	if err != nil {
		return "", ""
	}
	stamp := fmt.Sprintf("v4|%s|%d|%d", p, fi.Size(), fi.ModTime().Unix())
	for _, pkg := range extraPackages() {
		if fi, err := os.Stat(filepath.Join(modDir(gameRoot), "System", pkg+".u")); err == nil {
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
	go pc.export(gameRoot)
	return "working"
}

func (pc *previewCache) export(gameRoot string) {
	buildFolder.Lock()
	_, stamp := modelsStamp(gameRoot) // (a build waited for brings new models)
	err := exportTextures(gameRoot)
	buildFolder.Unlock()
	pc.mu.Lock()
	defer pc.mu.Unlock()
	pc.running, pc.source = false, stamp
	if err != nil {
		log.Printf("preview export failed: %v", err)
		pc.state = "failed"
		return
	}
	_ = os.WriteFile(filepath.Join(previewDir(), "stamp.txt"), []byte(stamp), 0o600)
	pc.state = "ready"
}

// exportTextures: the caller holds buildFolder.
func exportTextures(gameRoot string) error {
	dir := previewDir()
	_ = os.RemoveAll(dir)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	// The build instance: the game's packages plus the built ones.
	sys, err := ensureInstance(gameRoot, "Build", false)
	if err != nil {
		return err
	}
	ucc := filepath.Join(sys, "UCC.exe")
	if _, err := os.Stat(ucc); err != nil {
		return fmt.Errorf("UCC.exe not found (is M212 installed?)")
	}
	if err := uccExport(sys, "HPModels.u", "texture", "bmp", dir); err != nil {
		return err
	}
	meshDir := filepath.Join(dir, "mesh")
	if err := os.MkdirAll(meshDir, 0o700); err != nil {
		return err
	}
	if err := uccExport(sys, "HPModels.u", "skeletalmesh", "psk", meshDir); err != nil {
		return err
	}
	// Harry's animations: for the standing pose of the preview (pose.go)
	// and the characters' own animation sets (retarget.go).
	animDir := filepath.Join(dir, "anim")
	if err := os.MkdirAll(animDir, 0o700); err != nil {
		return err
	}
	if err := uccExport(sys, "HPModels.u", "animation", "psa", animDir); err != nil {
		log.Printf("preview: animations: %v", err)
	}
	// Only Harry's (and the own head poses, characters.go) are used; the
	// others would take about 150 MB.
	keep := append([]string{"skHarryAnims.psa", "skHarryQuidAnims.psa"}, ownHeadAnims()...)
	if others, err := os.ReadDir(animDir); err == nil {
		for _, e := range others {
			kept := false
			for _, k := range keep {
				kept = kept || strings.EqualFold(e.Name(), k)
			}
			if !kept {
				_ = os.Remove(filepath.Join(animDir, e.Name()))
			}
		}
	}
	for _, pkg := range extraPackages() {
		if _, err := os.Stat(filepath.Join(sys, pkg+".u")); err != nil {
			continue // not built on this PC
		}
		if err := uccExport(sys, pkg+".u", "texture", "bmp", dir); err != nil {
			log.Printf("preview: %s textures: %v", pkg, err)
		}
		if err := uccExport(sys, pkg+".u", "skeletalmesh", "psk", meshDir); err != nil {
			log.Printf("preview: %s models: %v", pkg, err)
		}
	}
	if err := completeModels(dir); err != nil {
		log.Printf("preview: %v", err)
	}
	return nil
}

func runUCC(sys, ucc string, args ...string) error {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, ucc, args...)
	// UCC splits its command line at the spaces of its own path ("C:\Program
	// Files (x86)\...") and takes the pieces for its arguments: only its name.
	cmd.Args[0] = filepath.Base(ucc)
	start := time.Now()
	cmd.Dir = sys
	// UCC asks for admin rights it does not need here: run it with the
	// user's normal rights, without a console window.
	cmd.Env = append(os.Environ(), "__COMPAT_LAYER=RunAsInvoker")
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000}
	out, err := cmd.CombinedOutput()
	if errors.Is(ctx.Err(), context.DeadlineExceeded) {
		err = errors.New("stopped after 5 minutes without an end")
	}
	if err != nil {
		log.Printf("ucc %s: %v\n%s", strings.Join(args, " "), err, lastLines(string(out), 12))
		if why := uccLogErrors(start); why != "" {
			return fmt.Errorf("%s (%v)", why, err)
		}
		return fmt.Errorf("%v: %s", err, lastLines(string(out), 1))
	}
	return nil
}

// uccExport has UCC export a package's objects of one kind into dir. UCC
// cannot write to a path with letters outside the PC's code page (a Windows
// user name is part of dir), so it writes beside itself, by a relative
// path, and the files are moved from there.
func uccExport(sys, pkg, kind, ext, dir string) error {
	const name = "Export"
	tmp := filepath.Join(filepath.Dir(sys), name)
	if err := os.RemoveAll(tmp); err != nil {
		return err
	}
	defer os.RemoveAll(tmp)
	if err := os.MkdirAll(tmp, 0o755); err != nil {
		return err
	}
	if err := runUCC(sys, filepath.Join(sys, "UCC.exe"), "batchexport", pkg, kind, ext, `..\`+name); err != nil {
		return err
	}
	return moveTree(tmp, dir)
}

// moveTree moves all files of src into dst (another drive too).
func moveTree(src, dst string) error {
	return filepath.WalkDir(src, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(src, p)
		if err != nil {
			return err
		}
		to := filepath.Join(dst, rel)
		if d.IsDir() {
			return os.MkdirAll(to, 0o755)
		}
		if os.Rename(p, to) == nil {
			return nil
		}
		return copyPlain(p, to)
	})
}

// lastLines: the last n lines with text.
func lastLines(s string, n int) string {
	var out []string
	for _, ln := range strings.Split(s, "\n") {
		if ln = strings.TrimSpace(ln); ln != "" {
			out = append(out, ln)
		}
	}
	return strings.Join(out[max(0, len(out)-n):], "\n")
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

// servePreview serves /preview/<name>.bmp (textures),
// /preview/mesh/<name>.psk (models) and /preview/posed/<name>.psk (models
// standing with a wand, pose.go) from the cache, nothing else.
func servePreview(w http.ResponseWriter, r *http.Request) {
	rel := strings.TrimPrefix(r.URL.Path, "/preview/")
	sub, ext, ctype := "Skins", ".bmp", "image/bmp"
	for _, d := range []string{"mesh", "posed"} {
		if strings.HasPrefix(rel, d+"/") {
			rel = strings.TrimPrefix(rel, d+"/")
			sub, ext, ctype = d, ".psk", "application/octet-stream"
		}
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
	if sub == "Skins" && r.URL.Query().Get("masked") == "1" {
		// A masked skin (glasses): the BMP keeps its see-through parts in
		// the alpha channel, which browsers ignore in BMPs.
		if png, err := maskedPNG(f, fi.Size()); err == nil {
			w.Header().Set("Content-Type", "image/png")
			w.Header().Set("Cache-Control", "max-age=3600")
			_, _ = w.Write(png)
			return
		}
		_, _ = f.Seek(0, io.SeekStart)
	}
	w.Header().Set("Content-Type", ctype)
	w.Header().Set("Cache-Control", "max-age=3600")
	http.ServeContent(w, r, "", fi.ModTime(), f)
}

// seeThrough: a 32-bit BMP with see-through parts (glasses).
func seeThrough(d []byte) bool {
	if len(d) < 54 || d[0] != 'B' || d[1] != 'M' || binary.LittleEndian.Uint16(d[28:]) != 32 {
		return false
	}
	for i := int(binary.LittleEndian.Uint32(d[10:])) + 3; i > 0 && i < len(d); i += 4 {
		if d[i] == 0 {
			return true
		}
	}
	return false
}

// maskedPNG turns a 32-bit BMP into a PNG that keeps its alpha channel.
func maskedPNG(f io.Reader, size int64) ([]byte, error) {
	d, err := io.ReadAll(io.LimitReader(f, size))
	if err != nil || len(d) < 54 || d[0] != 'B' || d[1] != 'M' {
		return nil, fmt.Errorf("not a bmp")
	}
	off := int(binary.LittleEndian.Uint32(d[10:]))
	w := int(int32(binary.LittleEndian.Uint32(d[18:])))
	h := int(int32(binary.LittleEndian.Uint32(d[22:])))
	bpp := binary.LittleEndian.Uint16(d[28:])
	comp := binary.LittleEndian.Uint32(d[30:])
	flip := h > 0
	if h < 0 {
		h = -h
	}
	if bpp != 32 || (comp != 0 && comp != 3) || w <= 0 || w > 4096 || h <= 0 || h > 4096 || off < 0 || off+w*h*4 > len(d) {
		return nil, fmt.Errorf("unsupported bmp")
	}
	img := image.NewNRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		row := y
		if flip {
			row = h - 1 - y
		}
		for x := 0; x < w; x++ {
			p := d[off+(row*w+x)*4:]
			img.SetNRGBA(x, y, color.NRGBA{p[2], p[1], p[0], p[3]})
		}
	}
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}
