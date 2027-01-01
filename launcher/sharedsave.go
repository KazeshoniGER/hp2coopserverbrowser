package main

import (
	"cmp"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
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
	// Older copies stay as a way back (a save made at a bad moment, or by a
	// partner who wants to spoil the game).
	// Three for each partner, so a stranger cannot push out a friend's.
	sharedSaveKeep   = 3
	sharedSavePlaces = 12
	sharedSaveApart  = 2 * sharedSaveSkew // so a start point fits only one of them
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

// sharedSaveFile: place n for a copy. The records say whose it is and from
// when, not the place.
func sharedSaveFile(n int) string {
	base := filepath.Join(settingsDir(), "shared"+profileSuffix)
	if n > 0 {
		base += "-old" + strconv.Itoa(n)
	}
	return base
}

type sharedSaveCopy struct {
	sharedSaveRecord
	base string
}

// sharedSaves: all copies, newest first.
func sharedSaves() []sharedSaveCopy {
	var all []sharedSaveCopy
	for n := range sharedSavePlaces {
		if rec, ok := readSharedSave(sharedSaveFile(n)); ok {
			all = append(all, sharedSaveCopy{rec, sharedSaveFile(n)})
		}
	}
	slices.SortStableFunc(all, func(a, b sharedSaveCopy) int { return cmp.Compare(b.At, a.At) })
	return all
}

// placeForSave: where the next copy with this partner goes. Many saves in a
// row replace only their newest copy; a third older one replaces the oldest.
// Other partners' copies stay, unless every place is taken: then the oldest
// goes that is not somebody's only or newest one.
func placeForSave(partnerPK string, at int64) string {
	all := sharedSaves()
	var mine []sharedSaveCopy
	used := map[string]bool{}
	seen := map[string]bool{}
	victim, spare := "", ""
	for _, c := range all {
		used[c.base] = true
		victim = c.base
		if seen[c.PartnerPK] {
			spare = c.base
		}
		seen[c.PartnerPK] = true
		if c.PartnerPK == partnerPK {
			mine = append(mine, c)
		}
	}
	if len(mine) > 1 {
		if d := mine[0].At - mine[1].At; d < int64(sharedSaveApart/time.Second) {
			return mine[0].base
		}
	}
	if len(mine) >= sharedSaveKeep {
		return mine[len(mine)-1].base
	}
	for n := range sharedSavePlaces {
		if !used[sharedSaveFile(n)] {
			return sharedSaveFile(n)
		}
	}
	if spare != "" {
		return spare
	}
	return victim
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

// renameFile tries again for a moment: a virus scanner or OneDrive may hold it.
func renameFile(from, to string) error {
	err := os.Rename(from, to)
	for try := 0; err != nil && !os.IsNotExist(err) && try < 5; try++ {
		time.Sleep(100 * time.Millisecond)
		err = os.Rename(from, to)
	}
	return err
}

// moveSave puts a finished copy and its map states in the place of another.
func moveSave(src, dst string) error {
	for _, ext := range saveParts {
		// (replaces the old part; without a new one that goes, too)
		err := renameFile(src+ext, dst+ext)
		if os.IsNotExist(err) {
			os.Remove(dst + ext)
		} else if err != nil {
			return err
		}
	}
	// file by file: where Windows redirects the settings folder (a launcher
	// started from a packaged app), folders can be neither moved nor removed
	from, to := keptStateDir(src), keptStateDir(dst)
	if err := clearMapStates(to); err != nil {
		return err
	}
	if err := os.MkdirAll(to, 0o755); err != nil {
		return err
	}
	for _, n := range mapStates(from) {
		if err := renameFile(filepath.Join(from, n), filepath.Join(to, n)); err != nil {
			return err
		}
	}
	os.Remove(from) // (empty now; one that stays does no harm)
	return nil
}

// Beside its save slot the game keeps a file per map ("<map>_pa.usa") with
// what was left there: where the people stood, which beans are taken. It uses
// them whatever game is started next, so one from another game puts people
// and beans in other places than the partner has. They belong to the save:
// kept and put back with it, and gone when a game starts from a chapter.
const (
	mapStateSuffix = "_pa.usa"
	mapStateMax    = 200 // files; the game has about 50 maps
)

func mapStates(dir string) []string {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil
	}
	var names []string
	for _, e := range entries {
		if e.Type().IsRegular() && strings.HasSuffix(strings.ToLower(e.Name()), mapStateSuffix) && len(names) < mapStateMax {
			names = append(names, e.Name())
		}
	}
	return names
}

// slotStateDirs: the slot's own, and the one the game works with.
func slotStateDirs(slot string) []string {
	dir := filepath.Dir(slot)
	return []string{dir, filepath.Join(dir, "cache")}
}

func clearMapStates(dir string) error {
	var failed error
	for _, n := range mapStates(dir) {
		p := filepath.Join(dir, n)
		err := os.Remove(p)
		// (a virus scanner or OneDrive may hold it for a moment)
		for try := 0; err != nil && !os.IsNotExist(err) && try < 5; try++ {
			time.Sleep(100 * time.Millisecond)
			err = os.Remove(p)
		}
		if err != nil && !os.IsNotExist(err) {
			failed = err
		}
	}
	return failed
}

// copyMapStatesOf copies them while the game runs: on a level change it may
// just be writing them, so one that fails starts again.
func copyMapStatesOf(src, dst string, wait time.Duration) error {
	err := copyMapStates(src, dst)
	for try := 0; err != nil && try < 5; try++ {
		time.Sleep(wait)
		err = copyMapStates(src, dst)
	}
	return err
}

// copyMapStates makes those in dst the same as those in src.
func copyMapStates(src, dst string) error {
	if err := clearMapStates(dst); err != nil {
		return err
	}
	for _, n := range mapStates(src) {
		if err := copyFile(filepath.Join(src, n), filepath.Join(dst, n)); err != nil {
			return err
		}
	}
	return nil
}

// forgetMapStates: a game that does not go on from a save starts on maps
// nobody has been to. What the last save left there is set aside, for the
// case that this game ends without one of its own.
func forgetMapStates(player string) {
	if slot := slotSave(player); slot != "" {
		// (what could not be put back yet stays the copy that counts)
		if settleSlotStates(slot) == nil {
			setSlotStatesAside(slot)
		}
		forgetSlotStates(slot)
	}
}

// settleMapStates: the save slot and the states on the maps belong together
// again (after a game, and before one: the launcher may have been closed).
func settleMapStates(player string) {
	if slot := slotSave(player); slot != "" {
		settleSlotStates(slot)
	}
}

func asideDir(slot string) string { return slot + "-before" }

// saveStamp tells one save in the slot from the next; "" without one.
func saveStamp(slot string) string {
	st, err := os.Stat(slot + saveParts[0])
	if err != nil {
		return ""
	}
	return fmt.Sprintf("%d %d", st.Size(), st.ModTime().UnixNano())
}

func setSlotStatesAside(slot string) error {
	stamp := saveStamp(slot)
	if stamp == "" {
		return nil
	}
	aside := asideDir(slot)
	for i, dir := range slotStateDirs(slot) {
		to := filepath.Join(aside, strconv.Itoa(i))
		err := os.MkdirAll(to, 0o700)
		if err == nil {
			err = copyMapStates(dir, to)
		}
		if err != nil {
			log.Println("map states set aside:", err)
			os.RemoveAll(aside)
			return err
		}
	}
	// (last: without it the rest does not count)
	if err := os.WriteFile(filepath.Join(aside, "save"), []byte(stamp), 0o600); err != nil {
		log.Println("map states set aside:", err)
		os.RemoveAll(aside)
		return err
	}
	return nil
}

func settleSlotStates(slot string) error {
	aside := asideDir(slot)
	stamp, err := os.ReadFile(filepath.Join(aside, "save"))
	if err == nil && string(stamp) == saveStamp(slot) {
		for i, dir := range slotStateDirs(slot) {
			if err := copyMapStates(filepath.Join(aside, strconv.Itoa(i)), dir); err != nil {
				log.Println("map states put back:", err)
				return err // they stay aside: the next time
			}
		}
	}
	return os.RemoveAll(aside)
}

// (one that stays is no reason not to play)
func forgetSlotStates(slot string) {
	for _, dir := range slotStateDirs(slot) {
		if err := clearMapStates(dir); err != nil {
			log.Println("old map states:", err)
		}
	}
}

func keptStateDir(base string) string { return base + "-maps" }

func readSharedSave(base string) (sharedSaveRecord, bool) {
	var rec sharedSaveRecord
	b, err := os.ReadFile(base + ".json")
	if err != nil || json.Unmarshal(b, &rec) != nil {
		return rec, false
	}
	if !mapNameRe.MatchString(rec.Map) || rec.At <= 0 || rec.PartnerPK == "" {
		return rec, false
	}
	if st, err := os.Stat(base + ".usa"); err != nil || st.Size() == 0 || st.Size() > sharedSaveMax {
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

// one at a time: two saves shortly after each other must not mix
var sharedSaveMu sync.Mutex

// keepSharedSave runs when our game made a shared save on mapName.
func (a *App) keepSharedSave(r *room, mapName string) {
	if !mapNameRe.MatchString(mapName) {
		return
	}
	a.keeping.Add(1)
	defer a.keeping.Add(-1)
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
	sharedSaveMu.Lock()
	defer sharedSaveMu.Unlock()
	src := slotSave(player)
	if src == "" {
		return
	}
	dst := placeForSave(rec.PartnerPK, rec.At)
	// beside the old copy first: one that fails leaves that as it was
	fresh := dst + "-new"
	if err := copySave(src, fresh); err != nil {
		log.Println("shared save: copy failed:", err)
		return
	}
	if err := copyMapStatesOf(filepath.Dir(src), keptStateDir(fresh), time.Second); err != nil {
		// without them the two worlds would differ: rather an older one
		log.Println("shared save: map states:", err)
		return
	}
	old, _ := os.ReadFile(dst + ".json")
	os.Remove(dst + ".json") // (counts again only when it is complete)
	if err := moveSave(fresh, dst); err != nil {
		log.Println("shared save: could not put it in its place:", err)
		// not even the first part was moved: the old save is still whole
		if _, err := os.Stat(fresh + saveParts[0]); err == nil && len(old) > 0 {
			os.WriteFile(dst+".json", old, 0o600)
		}
		return
	}
	b, _ := json.Marshal(rec)
	if err := os.WriteFile(dst+".json", b, 0o600); err != nil {
		log.Println("shared save: record failed:", err)
		return
	}
	log.Println("shared save kept:", mapName)
}

// sharedStarts: the start points for our shared saves, newest first.
func sharedStarts() []StartOption {
	var opts []StartOption
	for _, c := range sharedSaves() {
		opts = append(opts, StartOption{ID: saveStartID(c), Partner: cleanName(c.PartnerName, 20), PartnerID: c.PartnerPK})
	}
	return opts
}

// deleteSharedSave removes our copy behind a start point id for good. Only an
// id of our own list counts, never a file name.
func deleteSharedSave(id string) error {
	sharedSaveMu.Lock()
	defer sharedSaveMu.Unlock()
	for _, c := range sharedSaves() {
		if saveStartID(c) != id {
			continue
		}
		// (first: without its record the rest does not count)
		if err := os.Remove(c.base + ".json"); err != nil {
			return err
		}
		for _, ext := range saveParts {
			os.Remove(c.base + ext)
		}
		clearMapStates(keptStateDir(c.base))
		os.Remove(keptStateDir(c.base))
		log.Println("shared save deleted:", c.Map)
		return nil
	}
	return E("err.badStartPoint")
}

// DeleteSave deletes one of our shared saves, from the options or the lobby.
func (a *App) DeleteSave(id string) error {
	a.mu.Lock()
	r := a.room
	busy := a.game.Running() || (r != nil && (r.inGame || r.launching))
	picked := r != nil && r.start == id
	a.mu.Unlock()
	if busy {
		return E("err.gameAlreadyRunning")
	}
	if err := deleteSharedSave(id); err != nil {
		return err
	}
	if !picked {
		return nil
	}
	if r.isHost {
		return a.SetStartPoint("new")
	}
	return a.SetReady(false) // we cannot start from it any more
}

func saveStartID(c sharedSaveCopy) string {
	return "save:" + c.Map + ":" + strconv.FormatInt(c.At, 10)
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

// matchSharedSave: which of our copies belongs to the start point id, made
// with the player partnerPK? The one nearest in time. Returns the map to
// start on and the copy.
func matchSharedSave(id, partnerPK string) (mapName, base string, ok bool) {
	want, at, ok := parseSaveStart(id)
	if !ok {
		return "", "", false
	}
	best := int64(sharedSaveSkew/time.Second) + 1
	for _, c := range sharedSaves() {
		if !strings.EqualFold(c.Map, want) || c.PartnerPK != partnerPK {
			continue
		}
		if d := max(c.At-at, at-c.At); d < best {
			best, mapName, base = d, c.Map, c.base
		}
	}
	return mapName, base, base != ""
}

// restoreSharedSave puts the copy for this start point into the save slot of
// this role.
func restoreSharedSave(id, partnerPK, player string) error {
	sharedSaveMu.Lock()
	defer sharedSaveMu.Unlock()
	_, base, ok := matchSharedSave(id, partnerPK)
	dst := slotSave(player)
	if !ok || dst == "" {
		return os.ErrNotExist
	}
	return restoreSlot(base, dst)
}

// restoreSlot: all of it is copied beside the slot first, so a copy that
// fails leaves the slot as it was.
func restoreSlot(base, slot string) error {
	next := slot + "-coop"
	defer func() {
		for _, ext := range saveParts {
			os.Remove(next + ext)
		}
		os.RemoveAll(keptStateDir(next))
	}()
	if err := copySave(base, next); err != nil {
		return err
	}
	if err := copyMapStates(keptStateDir(base), keptStateDir(next)); err != nil {
		return err
	}
	// (one that fails from here on: the states go back to the save they
	// belong to, as long as that one is still there)
	// (first what an earlier game left aside: that copy is the right one)
	if err := settleSlotStates(slot); err != nil {
		return err
	}
	if err := setSlotStatesAside(slot); err != nil {
		return err
	}
	defer settleSlotStates(slot)
	for _, dir := range slotStateDirs(slot) {
		if err := copyMapStates(keptStateDir(next), dir); err != nil {
			return err
		}
	}
	return copySave(next, slot)
}
