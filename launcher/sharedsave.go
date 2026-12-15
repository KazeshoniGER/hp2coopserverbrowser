package main

import (
	"encoding/json"
	"io"
	"log"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// The last shared save: continue a co-op game later (after a crash of the
// host's game, a restart, the next day) with the start point "save".
//
// Every shared save is made in both games at about the same moment
// (HP2CoopExt CoopExtSave). After each one the game tells its launcher
// ("L|SAVED|<map>"), which keeps a copy of its own save file with the map,
// the time and the partner's key. A solo game uses the same save slot as the
// host, so the slot itself cannot be trusted later.
//
// Starting from it: the host offers "save:<map>:<unix time>"; each launcher
// checks that its own copy is from that map, with that partner, and at most
// sharedSaveSkew apart, and puts its copy back into its slot. No save file
// ever leaves the PC.

const (
	sharedSaveSkew = 10 * time.Minute
	sharedSaveMax  = 64 << 20 // bytes; a save is a few MB
)

// saveParts: the files of one save slot; the .usa is the save itself, the
// others (slot data, music) are optional.
var saveParts = []string{".usa", ".db", ".mus"}

type sharedSaveRecord struct {
	Map         string `json:"map"`
	At          int64  `json:"at"`
	PartnerPK   string `json:"partnerPK"`
	PartnerName string `json:"partnerName"`
}

func sharedSaveBase() string {
	return filepath.Join(settingsDir(), "shared"+profileSuffix)
}

// slotSave: the save slot the game of this role writes and loads (slot 0),
// without the extension.
func slotSave(player string) string {
	dirs := documentsDirs()
	if len(dirs) == 0 {
		return ""
	}
	return filepath.Join(dirs[0], "HP2Coop-"+player, "Save", "Save0")
}

// copySave copies the files of one save from src to dst (both without the
// extension); the .usa must be there, the rest is copied if it is.
func copySave(src, dst string) error {
	for i, ext := range saveParts {
		if _, err := os.Stat(src + ext); err != nil {
			if i == 0 {
				return err
			}
			os.Remove(dst + ext) // no stale part from another save
			continue
		}
		if err := copyFile(src+ext, dst+ext); err != nil {
			return err
		}
	}
	return nil
}

func loadSharedSave() (sharedSaveRecord, bool) {
	var rec sharedSaveRecord
	b, err := os.ReadFile(sharedSaveBase() + ".json")
	if err != nil || json.Unmarshal(b, &rec) != nil {
		return rec, false
	}
	if !mapNameRe.MatchString(rec.Map) || rec.At <= 0 || rec.PartnerPK == "" {
		return rec, false
	}
	if st, err := os.Stat(sharedSaveBase() + ".usa"); err != nil || st.Size() == 0 || st.Size() > sharedSaveMax {
		return rec, false
	}
	return rec, true
}

// copyFile copies src to dst through a temporary file (never a half file).
func copyFile(src, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	if st, err := in.Stat(); err != nil || st.Size() == 0 || st.Size() > sharedSaveMax {
		return os.ErrInvalid
	}
	if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
		return err
	}
	tmp := dst + ".tmp"
	out, err := os.Create(tmp)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, io.LimitReader(in, sharedSaveMax)); err != nil {
		out.Close()
		os.Remove(tmp)
		return err
	}
	if err := out.Close(); err != nil {
		os.Remove(tmp)
		return err
	}
	return os.Rename(tmp, dst)
}

// keepSharedSave runs when our game made a shared save on mapName.
func (a *App) keepSharedSave(r *room, mapName string) {
	if !mapNameRe.MatchString(mapName) {
		return
	}
	a.mu.Lock()
	ok := a.room == r && r.started && !r.alone && !r.hostAlone && r.peerPK != ""
	rec := sharedSaveRecord{Map: mapName, At: time.Now().Unix(), PartnerPK: r.peerPK, PartnerName: r.peerName}
	player := "P2"
	if r.isHost {
		player = "P1"
	}
	a.mu.Unlock()
	if !ok {
		return
	}
	// the game writes the file while it saves; give it a moment
	time.Sleep(1500 * time.Millisecond)
	src := slotSave(player)
	if src == "" {
		return
	}
	if err := copySave(src, sharedSaveBase()); err != nil {
		log.Println("shared save: copy failed:", err)
		return
	}
	b, _ := json.Marshal(rec)
	if err := os.WriteFile(sharedSaveBase()+".json", b, 0o600); err != nil {
		log.Println("shared save: record failed:", err)
		return
	}
	log.Println("shared save kept:", mapName)
}

// sharedStartID is the start point for our last shared save ("" if none).
func sharedStartID() string {
	rec, ok := loadSharedSave()
	if !ok {
		return ""
	}
	return "save:" + rec.Map + ":" + strconv.FormatInt(rec.At, 10)
}

// parseSaveStart splits "save:<map>:<unix time>".
func parseSaveStart(id string) (mapName string, at int64, ok bool) {
	rest, found := strings.CutPrefix(id, "save:")
	if !found {
		return "", 0, false
	}
	i := strings.LastIndexByte(rest, ':')
	if i <= 0 {
		return "", 0, false
	}
	mapName = rest[:i]
	at, err := strconv.ParseInt(rest[i+1:], 10, 64)
	if err != nil || at <= 0 || !mapNameRe.MatchString(mapName) {
		return "", 0, false
	}
	return mapName, at, true
}

// matchSharedSave: does our copy belong to the start point id, made with
// the player partnerPK? Then it returns the map to start on.
func matchSharedSave(id, partnerPK string) (string, bool) {
	mapName, at, ok := parseSaveStart(id)
	if !ok {
		return "", false
	}
	rec, ok := loadSharedSave()
	if !ok || !strings.EqualFold(rec.Map, mapName) || rec.PartnerPK != partnerPK {
		return "", false
	}
	d := rec.At - at
	if d < 0 {
		d = -d
	}
	if time.Duration(d)*time.Second > sharedSaveSkew {
		return "", false
	}
	return rec.Map, true
}

// restoreSharedSave puts our copy into the save slot of this role.
func restoreSharedSave(player string) error {
	dst := slotSave(player)
	if dst == "" {
		return os.ErrNotExist
	}
	return copySave(sharedSaveBase(), dst)
}
