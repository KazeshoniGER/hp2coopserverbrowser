package main

// The co-op builds on the HP2 PC Extended Mod (DivingDeep39 and Liuke
// Withoutacoolname, https://hp-games.net/mods-cs-hp2pcextendedmod-en) and
// its add-ons. Every player installs it themselves; the launcher only
// recognises it, takes the classes of the player's own Extended HGame.u
// as the base of the co-op build (modbuild.go) and compares the installed
// version with the partner's before joining. Nothing of it is downloaded
// or passed on.

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
)

// extendedAddOn: an optional add-on, recognised by the note it puts into
// the game folder, and the map it adds or replaces.
type extendedAddOn struct {
	id, note, mapFile string
}

var extendedAddOns = []extendedAddOn{
	{"fc", "AdvFC DISCLAIMER - Please Read.txt", "FlyingFordCutscene.unr"},
	{"adv4", "Adv4 DISCLAIMER - Please Read.txt", "Adv4Greenhouse.unr"},
	{"adv10", "Adv10 DISCLAIMER - Please Read.txt", "Adv10Hermione_Extended.unr"},
}

var (
	extVersionFileRe = regexp.MustCompile(`(?i)^v\.(\d{4}-\d{2}-\d{2})\.txt$`)
	// What a lobby may announce (LobbyInfo.Game).
	gameTagRe = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}(\+(fc|adv4|adv10))* [0-9a-f]{6}$`)
)

// ExtendedInfo is what the launcher found of the Extended Mod.
type ExtendedInfo struct {
	OK      bool     `json:"ok"`
	Version string   `json:"version,omitempty"` // e.g. 2025-12-07
	AddOns  []string `json:"addOns,omitempty"`  // fc, adv4, adv10
	Tag     string   `json:"tag,omitempty"`     // version, add-ons and their maps, for the lobby
}

var extCache struct {
	sync.Mutex
	key  string
	info ExtendedInfo
}

// detectExtended looks at the game folder. Reading HGame.u happens only
// when its size or time changed.
func detectExtended(gameRoot string) ExtendedInfo {
	if gameRoot == "" {
		return ExtendedInfo{}
	}
	hg := filepath.Join(gameRoot, "System", "HGame.u")
	fi, err := os.Stat(hg)
	if err != nil {
		return ExtendedInfo{}
	}
	version := ""
	if ents, err := os.ReadDir(gameRoot); err == nil {
		for _, e := range ents {
			if m := extVersionFileRe.FindStringSubmatch(e.Name()); m != nil && m[1] > version {
				version = m[1]
			}
		}
	}
	var addOns []string
	sizes := []string{version}
	for _, a := range extendedAddOns {
		if _, err := os.Stat(filepath.Join(gameRoot, a.note)); err == nil {
			addOns = append(addOns, a.id)
		}
		if mfi, err := os.Stat(filepath.Join(gameRoot, "Maps", a.mapFile)); err == nil {
			sizes = append(sizes, fmt.Sprintf("%s:%d", a.mapFile, mfi.Size()))
		}
	}
	key := fmt.Sprintf("%s|%d|%d|%s|%s", hg, fi.Size(), fi.ModTime().UnixNano(), strings.Join(addOns, "+"), strings.Join(sizes, "|"))
	extCache.Lock()
	defer extCache.Unlock()
	if extCache.key == key {
		return extCache.info
	}
	info := ExtendedInfo{Version: version, AddOns: addOns}
	// The Extended HGame.u has its own classes (DD39...); the plain game's
	// and M212's do not.
	if b, err := os.ReadFile(hg); err == nil && version != "" && bytes.Contains(b, []byte("DD39")) {
		info.OK = true
		sort.Strings(sizes)
		sum := sha256.Sum256([]byte(strings.Join(sizes, "|")))
		info.Tag = version
		for _, a := range addOns {
			info.Tag += "+" + a
		}
		info.Tag += " " + hex.EncodeToString(sum[:3])
	}
	extCache.key, extCache.info = key, info
	return info
}

// gameReady: M212 and the Extended Mod are installed.
func gameReady(gameRoot string) bool {
	return isGameRoot(gameRoot) && detectExtended(gameRoot).OK
}

// gameNotReady is the message for a folder that is not ready, or nil.
func gameNotReady(gameRoot string) error {
	if !isGameRoot(gameRoot) {
		return E("err.gameNotFound")
	}
	if !detectExtended(gameRoot).OK {
		return E("err.noExtended")
	}
	return nil
}

// gameTagText: a lobby's tag as players read it ("2025-12-07 + AdvFC").
func gameTagText(tag string) string {
	v, _, _ := strings.Cut(tag, " ")
	parts := strings.Split(v, "+")
	names := map[string]string{"fc": "AdvFC", "adv4": "Adv4", "adv10": "Adv10"}
	out := parts[0]
	for _, p := range parts[1:] {
		out += " + " + names[p]
	}
	return out
}
