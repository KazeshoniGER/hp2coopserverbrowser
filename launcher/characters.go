package main

import (
	_ "embed"
	"encoding/json"
	"strconv"
	"strings"
)

// characters.json is the single list of playable characters; the mod build
// (modbuild.go, characterListUC) generates CoopCharacterList.uc from it.
//
//go:embed characters.json
var charactersJSON []byte

type charDef struct {
	ID      string   `json:"id"`
	Name    string   `json:"name"`
	Group   string   `json:"group"`
	Mesh    string   `json:"mesh"`
	Height  float64  `json:"height"`
	Scale   float64  `json:"scale"`
	Looks   []string `json:"looks"`
	Package string   `json:"package"` // default HPModels
	// Voice: how Harry's shouts (spells, hits, jumps) are pitched for this
	// character: boy (default, unchanged), girl, woman or man.
	Voice string `json:"voice"`
	// OwnSkeleton: Harry's animations break this model's bones; it is
	// offered only when its own skeleton was built (retarget.go).
	OwnSkeleton bool `json:"ownSkeleton"`
	// OwnHead: neck, head and face hold the pose of the character's own
	// idle animation from the game (<mesh>Anims, sequence Idle) instead of
	// following Harry's; for heads built very differently (Dobby).
	OwnHead bool `json:"ownHead"`
}

// Character is what the UI gets.
type Character struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Group     string `json:"group"`
	Looks     int    `json:"looks"`     // number of look variants (0 = none)
	Available bool   `json:"available"` // kept for the UI
}

var (
	charDefs   = mustLoadCharacters()
	characters = func() []Character {
		out := make([]Character, 0, len(charDefs))
		for _, c := range charDefs {
			out = append(out, Character{ID: c.ID, Name: c.Name, Group: c.Group, Looks: len(c.Looks), Available: true})
		}
		return out
	}()
)

func mustLoadCharacters() []charDef {
	var f struct {
		Characters []charDef `json:"characters"`
	}
	if err := json.Unmarshal(charactersJSON, &f); err != nil {
		panic("characters.json: " + err.Error())
	}
	return f.Characters
}

// ownHeadAnims: the file names of the own animation sets the characters
// with OwnHead need (kept next to Harry's in the preview export).
func ownHeadAnims() []string {
	var out []string
	for _, c := range charDefs {
		if c.OwnHead {
			out = append(out, strings.TrimSuffix(c.Mesh, "Mesh")+"Anims.psa")
		}
	}
	return out
}

// ownHead tells whether the character with this model keeps its own head
// pose (charDef.OwnHead).
func ownHead(mesh string) bool {
	for _, c := range charDefs {
		if strings.EqualFold(c.Mesh, mesh) {
			return c.OwnHead
		}
	}
	return false
}

func findChar(id string) *charDef {
	for i := range charDefs {
		if charDefs[i].ID == id {
			return &charDefs[i]
		}
	}
	return nil
}

// splitCharID splits "student1_3" into ("student1", 3); look is -1 without suffix.
func splitCharID(id string) (string, int, bool) {
	base, suffix, has := strings.Cut(id, "_")
	if !has {
		return id, -1, true
	}
	if len(suffix) != 1 || suffix[0] < '0' || suffix[0] > '9' {
		return "", 0, false
	}
	n, _ := strconv.Atoi(suffix)
	return base, n, true
}

// validCharacter accepts "id" and, for characters with looks, "id_<n>".
func validCharacter(id string) bool {
	base, look, ok := splitCharID(id)
	if !ok {
		return false
	}
	c := findChar(base)
	if c == nil {
		return false
	}
	if look < 0 {
		return true
	}
	return look < len(c.Looks)
}

// previewPrefixes returns the texture name prefixes shown for a character
// (the files are <prefix>Tex<n>.bmp in the preview cache).
func previewPrefix(id string) string {
	base, look, ok := splitCharID(id)
	if !ok {
		return ""
	}
	c := findChar(base)
	if c == nil {
		return ""
	}
	if len(c.Looks) > 0 {
		if look < 0 {
			look = 0
		}
		if look >= len(c.Looks) {
			return ""
		}
		return c.Looks[look]
	}
	return strings.TrimSuffix(c.Mesh, "Mesh")
}
