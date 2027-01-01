package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"testing"
	"time"
)

func TestParseSaveStart(t *testing.T) {
	good := map[string]string{
		"save:Adv1Willow:1765000000": "Adv1Willow",
		"save:ADV1WILLOW:5":          "ADV1WILLOW",
	}
	for id, want := range good {
		m, _, ok := parseSaveStart(id)
		if !ok || m != want || !validStartSyntax(id) {
			t.Errorf("%q: got %q %v", id, m, ok)
		}
	}
	for _, id := range []string{"save:", "save:Adv1Willow", "save::5", "save:Adv1Willow:-3",
		"save:Adv1Willow:x", "save:../x:5", "save:a?b:5", "save:Adv1Willow:5:6", "save:Map Name:5"} {
		if _, _, ok := parseSaveStart(id); ok || validStartSyntax(id) {
			t.Errorf("%q should be refused", id)
		}
	}
}

func TestMatchSharedSave(t *testing.T) {
	// the launcher's folder lives under the user config dir (APPDATA)
	t.Setenv("APPDATA", t.TempDir())
	if err := os.MkdirAll(settingsDir(), 0o755); err != nil {
		t.Fatal(err)
	}
	if _, _, ok := matchSharedSave("save:Adv1Willow:100", "pk"); ok {
		t.Fatal("matched without a shared save")
	}
	now := time.Now().Unix()
	rec := sharedSaveRecord{Map: "Adv1Willow", At: now, PartnerPK: "partner", PartnerName: "Kaze"}
	b, _ := json.Marshal(rec)
	if err := os.WriteFile(sharedSaveFile(0)+".json", b, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(sharedSaveFile(0)+".usa", []byte("save"), 0o600); err != nil {
		t.Fatal(err)
	}
	id := func(m string, at int64) string { return "save:" + m + ":" + strconv.FormatInt(at, 10) }
	if ids := sharedStarts(); len(ids) != 1 || ids[0].ID != id("Adv1Willow", now) || ids[0].Partner != "Kaze" || ids[0].PartnerID != "partner" {
		t.Errorf("start ids %v", ids)
	}
	cases := []struct {
		id, pk string
		ok     bool
	}{
		{id("Adv1Willow", now+60), "partner", true},
		{id("ADV1WILLOW", now-300), "partner", true},
		{id("Adv1Willow", now+int64(sharedSaveSkew/time.Second)+1), "partner", false}, // too far apart
		{id("Adv4Greenhouse", now), "partner", false},                                 // another level
		{id("Adv1Willow", now), "someone else", false},                                // another partner
	}
	for _, c := range cases {
		if _, _, ok := matchSharedSave(c.id, c.pk); ok != c.ok {
			t.Errorf("%s with %s: got %v, want %v", c.id, c.pk, ok, c.ok)
		}
	}
	// restoring puts our copy into the slot and never a half file; a part
	// our copy does not have is removed from the slot
	dst := filepath.Join(t.TempDir(), "Save", "Save0")
	if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(dst+".mus", []byte("old music"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(sharedSaveFile(0)+".db", []byte("slot"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := copySave(sharedSaveFile(0), dst); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(dst + ".usa"); string(b) != "save" {
		t.Errorf("restored %q", b)
	}
	if b, _ := os.ReadFile(dst + ".db"); string(b) != "slot" {
		t.Errorf("restored slot data %q", b)
	}
	if _, err := os.Stat(dst + ".mus"); err == nil {
		t.Error("stale part of another save left in the slot")
	}
	if _, err := os.Stat(dst + ".usa.tmp"); err == nil {
		t.Error("temporary file left behind")
	}
}

// Many saves in a row leave the older copies alone; each start point finds
// its own copy; strangers do not push out a friend's saves.
func TestOlderSharedSaves(t *testing.T) {
	t.Setenv("APPDATA", t.TempDir())
	t.Setenv("XDG_CONFIG_HOME", os.Getenv("APPDATA"))
	if err := os.MkdirAll(settingsDir(), 0o755); err != nil {
		t.Fatal(err)
	}
	put := func(pk string, at int64) {
		dst := placeForSave(pk, at)
		b, _ := json.Marshal(sharedSaveRecord{Map: "Adv1Willow", At: at, PartnerPK: pk})
		if err := os.WriteFile(dst+".json", b, 0o600); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(dst+".usa", []byte(strconv.FormatInt(at, 10)), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	times := func(pk string) (ats []int64) {
		for _, c := range sharedSaves() {
			if c.PartnerPK == pk {
				ats = append(ats, c.At)
			}
		}
		return ats
	}
	for _, at := range []int64{10000, 20000, 30000, 30060, 30120, 30180} {
		put("friend", at)
	}
	want := []int64{30180, 30000, 20000}
	if got := times("friend"); !slices.Equal(got, want) {
		t.Fatalf("friend: %v, want %v", got, want)
	}
	for _, at := range want {
		_, base, ok := matchSharedSave("save:Adv1Willow:"+strconv.FormatInt(at, 10), "friend")
		if b, _ := os.ReadFile(base + ".usa"); !ok || string(b) != strconv.FormatInt(at, 10) {
			t.Errorf("%d: found %q", at, b)
		}
	}
	// a long evening with one stranger
	for at := int64(40000); at < 60000; at += 1500 {
		put("stranger", at)
	}
	if got := times("friend"); !slices.Equal(got, want) {
		t.Errorf("friend after a stranger: %v", got)
	}
	if got := times("stranger"); len(got) != sharedSaveKeep {
		t.Errorf("stranger: %v", got)
	}
	// more partners than places for three each: everybody's newest stays
	for i := range int64(sharedSavePlaces - 2) {
		put("p"+strconv.FormatInt(i, 10), 70000+i)
	}
	if got := times("friend"); len(got) == 0 || got[0] != want[0] {
		t.Errorf("friend's newest is gone: %v", got)
	}
}

// What a game left on its maps goes with its save: another game's is gone
// after a restore, and all of it when a game starts anew.
// The game may be writing its map states at that very moment.
func TestMapStatesAreCopiedLater(t *testing.T) {
	src, dst := t.TempDir(), t.TempDir()
	if err := os.WriteFile(filepath.Join(src, "Library_pa.usa"), []byte("state"), 0o600); err != nil {
		t.Fatal(err)
	}
	// something in the way of the copy, gone a little later
	block := filepath.Join(dst, "Library_pa.usa.tmp")
	if err := os.Mkdir(block, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := copyMapStates(src, dst); err == nil {
		t.Fatal("the test blocks nothing")
	}
	time.AfterFunc(80*time.Millisecond, func() { os.Remove(block) })
	if err := copyMapStatesOf(src, dst, 50*time.Millisecond); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(filepath.Join(dst, "Library_pa.usa")); string(b) != "state" {
		t.Error("not copied")
	}
}

func TestMapStatesBelongToTheSave(t *testing.T) {
	dir := t.TempDir()
	slot, base := filepath.Join(dir, "Save", "Save0"), filepath.Join(dir, "shared")
	put := func(path, text string) {
		t.Helper()
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(text), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	read := func(path string) string { b, _ := os.ReadFile(path); return string(b) }
	put(base+".usa", "save")
	put(filepath.Join(keptStateDir(base), "Library_pa.usa"), "ours")
	for _, d := range slotStateDirs(slot) {
		put(filepath.Join(d, "Library_pa.usa"), "other")
		put(filepath.Join(d, "GROUNDS_HUB_PA.USA"), "other")
	}
	put(slot+".usa", "other")
	// a game without a save was cut off with its launcher: the states set
	// aside before it are the right ones
	if err := setSlotStatesAside(slot); err != nil {
		t.Fatal(err)
	}
	for _, d := range slotStateDirs(slot) {
		put(filepath.Join(d, "Library_pa.usa"), "cut off")
	}
	// the save itself cannot be put there: everything stays as it was
	blocked := slot + ".usa.tmp"
	if err := os.MkdirAll(blocked, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := restoreSlot(base, slot); err == nil {
		t.Error("a restore that cannot write the save must fail")
	}
	for _, d := range slotStateDirs(slot) {
		if len(mapStates(d)) != 2 || read(filepath.Join(d, "Library_pa.usa")) != "other" {
			t.Errorf("%s after a failed restore: %v", d, mapStates(d))
		}
	}
	os.Remove(blocked)
	if err := restoreSlot(base, slot); err != nil {
		t.Fatal(err)
	}
	for _, d := range slotStateDirs(slot) {
		if got := mapStates(d); !slices.Equal(got, []string{"Library_pa.usa"}) || read(filepath.Join(d, "Library_pa.usa")) != "ours" {
			t.Errorf("%s after a restore: %v", d, got)
		}
	}
	forgetSlotStates(slot)
	for _, d := range slotStateDirs(slot) {
		if got := mapStates(d); len(got) != 0 {
			t.Errorf("%s after a new start: %v", d, got)
		}
	}
	if read(slot+".usa") != "save" {
		t.Error("the save itself must stay")
	}
	// a game without a save of its own: the old one has its maps again
	for _, saved := range []bool{false, true} {
		for _, d := range slotStateDirs(slot) {
			put(filepath.Join(d, "Library_pa.usa"), "ours")
		}
		setSlotStatesAside(slot)
		forgetSlotStates(slot)
		want := "ours"
		if saved {
			put(slot+".usa", "a new save")
			want = "new"
		}
		for _, d := range slotStateDirs(slot) {
			put(filepath.Join(d, "Library_pa.usa"), "new")
			put(filepath.Join(d, "Duel01_pa.usa"), "new")
		}
		settleSlotStates(slot)
		for _, d := range slotStateDirs(slot) {
			if got := read(filepath.Join(d, "Library_pa.usa")); got != want || (len(mapStates(d)) == 1) == saved {
				t.Errorf("saved=%v: %s has %q, want %q (%v)", saved, d, got, want, mapStates(d))
			}
		}
		if _, err := os.Stat(asideDir(slot)); err == nil {
			t.Error("what was set aside is still there")
		}
	}
}

// After the host's game the next one starts from the last save of that game
// with that partner, and only from such a one.
func TestGoOnFromSave(t *testing.T) {
	t.Setenv("APPDATA", t.TempDir())
	if err := os.MkdirAll(settingsDir(), 0o755); err != nil {
		t.Fatal(err)
	}
	put := func(n int, pk string, at int64) {
		b, _ := json.Marshal(sharedSaveRecord{Map: "Adv1Willow", At: at, PartnerPK: pk})
		for ext, data := range map[string][]byte{".json": b, ".usa": []byte("save")} {
			if err := os.WriteFile(sharedSaveFile(n)+ext, data, 0o600); err != nil {
				t.Fatal(err)
			}
		}
	}
	put(0, "stranger", 5000)
	put(1, "friend", 900)
	for _, c := range []struct {
		pk, want string
		since    int64
	}{
		{"friend", "", 1000}, // only from an earlier game
		{"friend", "save:Adv1Willow:900", 900},
		{"stranger", "save:Adv1Willow:5000", 1000},
		{"nobody", "", 0},
	} {
		r := &room{isHost: true, peerPK: c.pk, peerReady: true, startedAt: time.Unix(c.since, 0)}
		a := &App{settings: &settingsStore{}, mode: "lobby", room: r}
		a.goOnFromSave(r)
		if r.start != c.want || r.peerReady != (c.want == "") || (a.status != nil) != (c.want != "") {
			t.Errorf("%s since %d: start %q, ready %v, status %v", c.pk, c.since, r.start, r.peerReady, a.status)
		}
	}

	// the game ended while its last save was still being copied
	r := &room{isHost: true, peerPK: "friend", startedAt: time.Unix(900, 0)}
	a := &App{settings: &settingsStore{}, mode: "lobby", room: r}
	a.keeping.Add(1)
	go func() {
		time.Sleep(150 * time.Millisecond)
		put(2, "friend", 1200)
		a.keeping.Add(-1)
	}()
	a.goOnFromSave(r)
	if r.start != "save:Adv1Willow:1200" {
		t.Errorf("did not wait for the last save: start %q", r.start)
	}
}

// Deleting takes only the chosen copy, with everything that belongs to it.
func TestDeleteSharedSave(t *testing.T) {
	t.Setenv("APPDATA", t.TempDir())
	now := time.Now().Unix()
	for n := range 2 {
		base := sharedSaveFile(n)
		if err := os.MkdirAll(keptStateDir(base), 0o755); err != nil {
			t.Fatal(err)
		}
		rec, _ := json.Marshal(sharedSaveRecord{Map: "Adv1Willow", At: now - int64(n), PartnerPK: "friend"})
		for path, data := range map[string][]byte{
			base + ".json": rec, base + ".usa": []byte("save"), base + ".db": []byte("slot"),
			filepath.Join(keptStateDir(base), "Adv1Willow_pa.usa"): []byte("map"),
		} {
			if err := os.WriteFile(path, data, 0o600); err != nil {
				t.Fatal(err)
			}
		}
	}
	for _, id := range []string{"", "new", "save:Adv1Willow:5", "save:../shared:5", "shared"} {
		if deleteSharedSave(id) == nil {
			t.Errorf("%q was accepted", id)
		}
	}
	if err := deleteSharedSave("save:Adv1Willow:" + strconv.FormatInt(now, 10)); err != nil {
		t.Fatal(err)
	}
	if left := sharedSaves(); len(left) != 1 || left[0].At != now-1 {
		t.Fatalf("left: %+v", left)
	}
	for _, gone := range []string{".json", ".usa", ".db", "-maps"} {
		if _, err := os.Stat(sharedSaveFile(0) + gone); !os.IsNotExist(err) {
			t.Errorf("%s is still there", gone)
		}
	}
	if len(mapStates(keptStateDir(sharedSaveFile(1)))) != 1 {
		t.Error("the other copy lost its map states")
	}
}
