package main

import (
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
)

// Start points the host can choose in the lobby.
//
//   "new"           new game in Privet Drive
//   "ch:<n>"        start of a chapter: the game's own chapter states
//                   (GState010 ... GState170). The game starts on its
//                   chapter transition map, which leads into the right level.
//   "map:<name>"    a custom map from the Maps folder (not an original map)
//   "save:<map>:<t>" the last shared save (sharedsave.go); each player loads
//                   their own copy, checked against the partner and time
//
// The guest receives the host's choice as text and checks it the same way;
// a map name is only ever looked up inside the guest's own Maps folder.

type chapterStart struct {
	State  string   // GState value
	Spells []string // spells learned before this chapter (names for AddToSpellBookByString)
}

// The spells of the lessons before the chapter, as the game teaches them
// (the lesson cutscenes: Rictusempra 02060, Skurge 05040, Diffindo 08040,
// Spongify 13040). A chapter that holds a lesson starts before it, so its
// spell is not given: it stays locked until that lesson, as in the game.
// Flipendo, Lumos and Alohomora every Harry knows from the start.
var chapters = []chapterStart{
	{"GState010", nil},
	{"GState040", []string{"Rictusempra"}},
	{"GState050", []string{"Rictusempra"}},
	{"GState070", []string{"Rictusempra", "Skurge"}},
	{"GState100", []string{"Rictusempra", "Skurge", "Diffindo"}},
	{"GState120", []string{"Rictusempra", "Skurge", "Diffindo"}},
	{"GState130", []string{"Rictusempra", "Skurge", "Diffindo"}},
	{"GState150", []string{"Rictusempra", "Skurge", "Diffindo", "Spongify"}},
	{"GState160", []string{"Rictusempra", "Skurge", "Diffindo", "Spongify"}},
	{"GState170", []string{"Rictusempra", "Skurge", "Diffindo", "Spongify"}},
}

const chapterMap = "Transition.unr"

// The game's own maps; everything else in Maps counts as a custom map.
var originalMaps = map[string]bool{}

func init() {
	for _, m := range strings.Fields(`Adv11aCorridor Adv11bSecrets Adv12Chamber Adv1Willow
		Adv3DungeonQuest Adv4Greenhouse Adv6Goyle Adv7SlythComRoom Adv8Forest Adv9Aragog Arena
		BeanRewardRoom Ch1Rictusempra Ch2Skurge Ch3Diffindo Ch4Spongify Ch6WizardCard Ch7Gryffindor
		Credits Duel01 Duel02 Duel03 Duel04 Duel05 Duel06 Duel07 Duel08 Duel09 Duel10 Entry
		Entryhall_hub FlyingFordCutScene Grandstaircase_hub GreatHall_G Grounds_Night Grounds_hub
		PrivetDr Quidditch Quidditch_Intro Sepia_Hallway Transition startup`) {
		originalMaps[strings.ToLower(m)] = true
	}
}

var mapNameRe = regexp.MustCompile(`^[A-Za-z0-9_\-]{1,64}$`)

// customMaps lists the extra maps in the game's Maps folder.
func customMaps(gameRoot string) []string {
	ents, err := os.ReadDir(filepath.Join(gameRoot, "Maps"))
	if err != nil {
		return nil
	}
	var out []string
	for _, e := range ents {
		name := e.Name()
		if e.IsDir() || !strings.EqualFold(filepath.Ext(name), ".unr") {
			continue
		}
		base := strings.TrimSuffix(name, filepath.Ext(name))
		if !mapNameRe.MatchString(base) || originalMaps[strings.ToLower(base)] {
			continue
		}
		out = append(out, base)
	}
	sort.Strings(out)
	if len(out) > 200 {
		out = out[:200]
	}
	return out
}

// StartOption is one entry of the start point list for the UI.
type StartOption struct {
	ID      string `json:"id"`
	Chapter int    `json:"chapter,omitempty"`
	Map     string `json:"map,omitempty"`
}

func startOptions(gameRoot string) []StartOption {
	opts := []StartOption{{ID: "new"}}
	for i := range chapters {
		opts = append(opts, StartOption{ID: "ch:" + itoa(i+1), Chapter: i + 1})
	}
	for _, m := range customMaps(gameRoot) {
		opts = append(opts, StartOption{ID: "map:" + m, Map: m})
	}
	return opts
}

func itoa(i int) string { return strconv.Itoa(i) }

// validStartSyntax checks only the form (used for the peer's choice).
func validStartSyntax(id string) bool {
	switch {
	case id == "new":
		return true
	case strings.HasPrefix(id, "ch:"):
		n := chapterIndex(id)
		return n >= 0
	case strings.HasPrefix(id, "map:"):
		return mapNameRe.MatchString(id[4:])
	case strings.HasPrefix(id, "save:"):
		_, _, ok := parseSaveStart(id)
		return ok
	}
	return false
}

func chapterIndex(id string) int {
	for i := range chapters {
		if id == "ch:"+itoa(i+1) {
			return i
		}
	}
	return -1
}

// resolveStart turns a start point into the map to launch and the chapter
// state/spells for the mod. ok is false when a custom map is missing here.
func resolveStart(gameRoot, id string) (mapFile, gstate, spells string, ok bool) {
	if i := chapterIndex(id); i >= 0 {
		return chapterMap, chapters[i].State, strings.Join(chapters[i].Spells, ","), true
	}
	if strings.HasPrefix(id, "map:") {
		name := id[4:]
		if !mapNameRe.MatchString(name) {
			return defaultMap, "", "", false
		}
		if _, err := os.Stat(filepath.Join(gameRoot, "Maps", name+".unr")); err != nil {
			return defaultMap, "", "", false
		}
		return name + ".unr", "", "", true
	}
	return defaultMap, "", "", true
}

// lobbyStartOptions: the start points of a co-op lobby (with the last
// shared save, if there is one).
func lobbyStartOptions(gameRoot string) []StartOption {
	opts := startOptions(gameRoot)
	if id := sharedStartID(); id != "" {
		opts = append([]StartOption{opts[0], {ID: id}}, opts[1:]...)
	}
	return opts
}

// roomStart resolves a lobby's start point for this player. problem is set
// when it cannot be started here (missing custom map, shared saves that do
// not belong together).
func roomStart(gameRoot, id, partnerPK string) (mapFile, gstate, spells string, problem *Msg) {
	if strings.HasPrefix(id, "save:") {
		m, ok := matchSharedSave(id, partnerPK)
		if !ok {
			return defaultMap, "", "", M("err.saveMismatch")
		}
		if _, err := os.Stat(filepath.Join(gameRoot, "Maps", m+".unr")); err != nil {
			return defaultMap, "", "", M("err.mapMissing", "map", m)
		}
		return m + ".unr", "LOADSAVE", "", nil
	}
	mapFile, gstate, spells, ok := resolveStart(gameRoot, id)
	if !ok {
		return mapFile, gstate, spells, M("err.mapMissing", "map", strings.TrimPrefix(id, "map:"))
	}
	return mapFile, gstate, spells, nil
}
