package main

import (
	"encoding/json"
	"os"
	"path/filepath"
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
	if _, ok := matchSharedSave("save:Adv1Willow:100", "pk"); ok {
		t.Fatal("matched without a shared save")
	}
	now := time.Now().Unix()
	rec := sharedSaveRecord{Map: "Adv1Willow", At: now, PartnerPK: "partner", PartnerName: "Kaze"}
	b, _ := json.Marshal(rec)
	if err := os.WriteFile(sharedSaveBase()+".json", b, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(sharedSaveBase()+".usa", []byte("save"), 0o600); err != nil {
		t.Fatal(err)
	}
	id := func(m string, at int64) string { return "save:" + m + ":" + strconv.FormatInt(at, 10) }
	if sharedStartID() != id("Adv1Willow", now) {
		t.Errorf("start id %q", sharedStartID())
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
		if _, ok := matchSharedSave(c.id, c.pk); ok != c.ok {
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
	if err := os.WriteFile(sharedSaveBase()+".db", []byte("slot"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := copySave(sharedSaveBase(), dst); err != nil {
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
