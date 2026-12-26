package main

// The textures HGame's #exec lines import, taken from the player's own
// HGame.u: exported with M212's UCC and put where those lines look for them.

import (
	"fmt"
	"log"
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

// minTextures: an HGame.u has over 300; far fewer means a broken export.
const minTextures = 250

var (
	reTexImport = regexp.MustCompile(`(?i)^\s*#exec\s+texture\s+import\b`)
	reExecArg   = regexp.MustCompile(`(?i)\b(file|group|name)\s*=\s*("[^"]*"|\S+)`)
	// A texture's file as an #exec line may name it: below Textures only.
	reTexFile = regexp.MustCompile(`(?i)^Textures(?:\\[A-Za-z0-9_\-]+)+\.png$`)
)

// texImport is one "#exec Texture Import" line.
type texImport struct {
	file string // "Textures\Icons\X.PNG"
	key  string // how the export names it: "icons/x"
}

// textureImports lists the import lines of a class that are not commented out.
func textureImports(content string) []texImport {
	var out []texImport
	for _, ln := range strings.Split(reBlockComment.ReplaceAllString(reLineComment.ReplaceAllString(content, " "), " "), "\n") {
		if !reTexImport.MatchString(ln) {
			continue
		}
		arg := map[string]string{}
		for _, m := range reExecArg.FindAllStringSubmatch(ln, -1) {
			arg[strings.ToLower(m[1])] = strings.Trim(m[2], `"`)
		}
		key := arg["name"]
		if arg["group"] != "" {
			key = arg["group"] + "/" + key
		}
		if arg["file"] != "" && arg["name"] != "" {
			out = append(out, texImport{arg["file"], strings.ToLower(key)})
		}
	}
	return out
}

// exportedTextures maps the exported pictures by group and name.
func exportedTextures(dir string) (map[string]string, error) {
	out := map[string]string{}
	err := filepath.WalkDir(dir, func(p string, d os.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.EqualFold(filepath.Ext(p), ".png") {
			return err
		}
		rel, err := filepath.Rel(dir, p)
		if err != nil {
			return err
		}
		out[strings.ToLower(filepath.ToSlash(strings.TrimSuffix(rel, filepath.Ext(rel))))] = p
		return nil
	})
	return out, err
}

// exportGameTextures writes the textures of the game's HGame.u beside its
// exported classes (exportGameClasses, which also checked that sys has the
// game's own file), once per version of that file, and returns their folder.
func exportGameTextures(sys, classes string) (string, error) {
	dir := filepath.Join(filepath.Dir(classes), "Textures")
	done := filepath.Join(filepath.Dir(classes), "textures-complete")
	if _, err := os.Stat(done); err == nil {
		return dir, nil
	}
	if err := os.RemoveAll(dir); err != nil {
		return "", err
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	if err := uccExport(sys, "HGame.u", "texture", "png", dir); err != nil {
		return "", err
	}
	have, err := exportedTextures(dir)
	if err != nil {
		return "", err
	}
	if len(have) < minTextures {
		return "", fmt.Errorf("the export is incomplete (%d textures)", len(have))
	}
	log.Printf("mod build: exported %d textures of the game's HGame.u", len(have))
	return dir, os.WriteFile(done, nil, 0o644)
}

// writeTextures puts the exported textures to the files below outRoot which
// the classes' import lines name. A line whose texture the game's HGame.u
// does not have either stays without a file: the compiler skips it.
func writeTextures(classes []*ucFile, texturesIn, outRoot string) error {
	have, err := exportedTextures(texturesIn)
	if err != nil {
		return err
	}
	// Nothing of an older build stays.
	if err := os.RemoveAll(filepath.Join(outRoot, "Textures")); err != nil {
		return err
	}
	written := map[string]bool{}
	for _, f := range classes {
		for _, t := range textureImports(f.content) {
			if written[strings.ToLower(t.file)] {
				continue
			}
			src := have[t.key]
			if src == "" || !reTexFile.MatchString(t.file) {
				log.Printf("mod build: %s: no texture for %s", f.class, t.file)
				continue
			}
			written[strings.ToLower(t.file)] = true
			b, err := os.ReadFile(src)
			if err != nil {
				return err
			}
			if err := writeFileAll(filepath.Join(outRoot, filepath.FromSlash(strings.ReplaceAll(t.file, `\`, "/"))), b); err != nil {
				return err
			}
		}
	}
	return nil
}
