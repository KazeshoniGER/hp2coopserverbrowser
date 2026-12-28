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

// gameStart is what a game starts with: the map file, and for a start in the
// middle of the story the game state and what the players must have by then.
type gameStart struct {
	Map    string // map file (default: Privet Drive)
	GState string // game state, or "LOADSAVE"; empty: a new game
	progress
}

// progress is what earlier chapters gave and later ones do not offer again.
type progress struct {
	Spells []string // names for AddToSpellBookByString
	Cards  []int    // wizard card numbers
	Beans  int
	Points int  // for Gryffindor
	Bicorn bool // the horn, until it is handed over in the entrance hall
}

// The game's own chapter states.
var chapters = []string{"GState010", "GState040", "GState050", "GState070", "GState100",
	"GState120", "GState130", "GState150", "GState160", "GState170"}

// A chapter starts with the scene that tells what happened before, and goes on
// from there. Not these: their scenes have no way out (the story never comes
// by there), and the one of GState120 skips the walk as Goyle and with it a
// level. They start where the story goes on.
const chapterMap = "Transition.unr"

var chapterMaps = map[string]string{
	"GState070": "Entryhall_hub.unr",
	"GState120": "Entryhall_hub.unr",
	"GState160": "Entryhall_hub.unr",
	"GState170": "Grandstaircase_hub.unr",
}

func mapOfChapter(state string) string {
	if m, ok := chapterMaps[state]; ok {
		return m
	}
	return chapterMap
}

// Maps outside the chapters that belong to one moment of the story.
var storyMaps = map[string]string{
	"cr_adv4greenhouseold":   "GState090",
	"library_night":          "GState150",
	"adv10hermione_extended": "GState160",
	"cr_adv10hermione":       "GState160",
}

// The lessons, and the state from which on their spell is known (the lesson
// cutscenes: Rictusempra 02060, Skurge 05040, Diffindo 08040, Spongify
// 13040). A chapter that holds a lesson starts before it: its spell stays
// locked until then, as in the game. Flipendo, Lumos and Alohomora every
// Harry knows from the start.
var lessons = []struct{ From, Spell string }{
	{"GState040", "Rictusempra"},
	{"GState070", "Skurge"},
	{"GState090", "Diffindo"},
	{"GState140", "Spongify"},
}

// A lesson gives 5, 10 and 15 house points for its three rounds, and is held
// only once.
const lessonPoints = 30

// The levels that can be played only once, the state from which on they are
// closed, and what lies in them: cards by number, beans with those in chests
// and cauldrons (read from the maps). The lessons, the castle and the
// grounds stay open: what is there can still be collected and is not given.
var closedLevels = []struct {
	Map, From string
	Cards     []int
	Beans     int
}{
	{"Adv1Willow", "GState010", []int{7}, 34},
	{"Adv3DungeonQuest", "GState070", []int{4, 46, 6, 42, 55}, 119},
	{"Arena", "GState080", nil, 16},
	{"Adv4Greenhouse", "GState095", []int{28, 90}, 53},
	{"Adv6Goyle", "GState120", []int{62, 22, 80, 83, 47, 44}, 123},
	{"Adv7SlythComRoom", "GState130", []int{3, 17, 95, 24, 67}, 35},
	{"Sepia_Hallway", "GState150", nil, 1},
	{"Library_Night", "GState160", nil, 8},
	{"Adv8Forest", "GState160", []int{65, 16, 86, 25, 57, 19}, 52},
	{"Adv10Hermione_Extended", "GState170", nil, 83},
}

// startAt: a start on this map in this state, with all that comes before it.
func startAt(mapFile, state string) gameStart {
	g := gameStart{Map: mapFile, GState: state}
	for _, l := range lessons {
		if state >= l.From {
			g.Spells = append(g.Spells, l.Spell)
			g.Points += lessonPoints
		}
	}
	for _, l := range closedLevels {
		if state >= l.From {
			g.Cards = append(g.Cards, l.Cards...)
			g.Beans += l.Beans
		}
	}
	g.Bicorn = state == "GState070" // Hermione gets it in this chapter
	return g
}

// The game's own maps and those of the Extended Mod's story; everything else in Maps counts as a custom map.
var originalMaps = map[string]bool{}

func init() {
	for _, m := range strings.Fields(`Adv11aCorridor Adv11bSecrets Adv12Chamber Adv1Willow
		Adv3DungeonQuest Adv4Greenhouse Adv6Goyle Adv7SlythComRoom Adv8Forest Adv9Aragog Arena
		BeanRewardRoom Ch1Rictusempra Ch2Skurge Ch3Diffindo Ch4Spongify Ch6WizardCard Ch7Gryffindor
		Credits Duel01 Duel02 Duel03 Duel04 Duel05 Duel06 Duel07 Duel08 Duel09 Duel10 Entry
		Entryhall_hub FlyingFordCutScene Grandstaircase_hub GreatHall_G GreatHall_S Grounds_Night
		Grounds_hub Library PrivetDr Quidditch Quidditch_Intro Quidditch_Match Sepia_Hallway Transition startup`) {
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
	Partner string `json:"partner,omitempty"` // of a shared save
	// ... and their key: a name can change or be used twice
	PartnerID string `json:"partnerId,omitempty"`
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

// resolveStart turns a start point into what to launch. ok is false when a
// custom map is missing here.
func resolveStart(gameRoot, id string) (g gameStart, ok bool) {
	g.Map = defaultMap
	if i := chapterIndex(id); i >= 0 {
		return startAt(mapOfChapter(chapters[i]), chapters[i]), true
	}
	if name, isMap := strings.CutPrefix(id, "map:"); isMap {
		if !mapNameRe.MatchString(name) {
			return g, false
		}
		if _, err := os.Stat(filepath.Join(gameRoot, "Maps", name+".unr")); err != nil {
			return g, false
		}
		g.Map = name + ".unr"
		if state := storyMaps[strings.ToLower(name)]; state != "" {
			g = startAt(g.Map, state)
		}
	}
	return g, true
}

// lobbyStartOptions: the start points of a co-op lobby (with the last
// shared saves, if there are any).
func lobbyStartOptions(gameRoot string) []StartOption {
	opts := startOptions(gameRoot)
	all := opts[:1:1]
	all = append(all, sharedStarts()...)
	return append(all, opts[1:]...)
}

// loadingMap: where a game waits that loads a save on mapFile. Not on that map
// itself: the engine puts what it loads in the place of what has the same name
// there, and crashes if one of them is somebody else (students who come at
// random).
func loadingMap(gameRoot, mapFile string) string {
	if _, err := os.Stat(filepath.Join(gameRoot, "Maps", emptyMap)); err != nil {
		return mapFile
	}
	return emptyMap
}

// roomStart resolves a lobby's start point for this player. problem is set
// when it cannot be started here (missing custom map, shared saves that do
// not belong together).
func roomStart(gameRoot, id, partnerPK string) (g gameStart, problem *Msg) {
	g.Map = defaultMap
	if strings.HasPrefix(id, "save:") {
		m, _, ok := matchSharedSave(id, partnerPK)
		if !ok {
			return g, M("err.saveMismatch")
		}
		if _, err := os.Stat(filepath.Join(gameRoot, "Maps", m+".unr")); err != nil {
			return g, M("err.mapMissing", "map", m)
		}
		return gameStart{Map: loadingMap(gameRoot, m+".unr"), GState: "LOADSAVE"}, nil
	}
	g, ok := resolveStart(gameRoot, id)
	if !ok {
		return g, M("err.mapMissing", "map", strings.TrimPrefix(id, "map:"))
	}
	return g, nil
}
