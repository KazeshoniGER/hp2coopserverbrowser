package main

import (
	"bytes"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

// Our keys on the game's own page of key bindings (M212FEBindPage). The page
// reads two lists from the System folder, one line for each of its 24 places
// (two columns of 12): M212ControlMap.gin has the commands,
// M212ControlMap_Lang.<ext> their names; the same with _Controller for
// gamepads. An instance gets its own copies with our rows added; the game's
// files stay as they are.

var keyRows = []struct{ command, text string }{
	{"QuickSave", "QuickButtonText"},
	{"QuickLoad", "QuickLoadText"},
}

const keyColumn = 12

var keyLists = []string{"M212ControlMap", "M212ControlMap_Controller"}

func isKeyList(name string) bool {
	low := strings.ToLower(name)
	for _, l := range keyLists {
		l = strings.ToLower(l)
		if low == l+".gin" || strings.HasPrefix(low, l+"_lang.") {
			return true
		}
	}
	return false
}

// addKeyRows writes the instance's key lists, made anew from the game's.
func addKeyRows(base, sys string) error {
	for _, list := range keyLists {
		raw, err := os.ReadFile(filepath.Join(base, list+".gin"))
		if errors.Is(err, fs.ErrNotExist) {
			continue // an M212 without this page
		}
		if err != nil {
			return err
		}
		rows, nl := iniLines(gameFileText(raw))
		at := keyRowsAt(rows)
		if at >= 0 {
			for i, r := range keyRows {
				rows = setRow(rows, at+i, "ingame:"+r.command)
			}
			raw = gameFileBytes(strings.Join(rows, nl))
		}
		if err := writeChanged(filepath.Join(sys, list+".gin"), raw); err != nil {
			return err
		}
		names, _ := filepath.Glob(filepath.Join(base, list+"_Lang.*"))
		for _, f := range names {
			b, err := os.ReadFile(f)
			if err != nil {
				return err
			}
			if at >= 0 {
				lines, nl := iniLines(gameFileText(b))
				for i, r := range keyRows {
					lines = setRow(lines, at+i, "Localization."+gameTextPkg+"."+r.text)
				}
				b = gameFileBytes(strings.Join(lines, nl))
			}
			if err := writeChanged(filepath.Join(sys, filepath.Base(f)), b); err != nil {
				return err
			}
		}
	}
	return nil
}

// keyRowsAt: where our rows go: the free end of the first column, else after
// the last row (the page makes a new one when it is full). -1: the list has
// our commands already.
func keyRowsAt(rows []string) int {
	last := -1
	for i, r := range rows {
		for _, k := range keyRows {
			if strings.HasSuffix(strings.ToLower(strings.TrimSpace(r)), ":"+strings.ToLower(k.command)) {
				return -1
			}
		}
		if !blankRow(r) {
			last = i
		}
	}
	at := keyColumn - len(keyRows)
	for i := at - 1; i < keyColumn; i++ { // (one row stays free above)
		if i < len(rows) && !blankRow(rows[i]) {
			return last + 1
		}
	}
	return at
}

func blankRow(r string) bool {
	r = strings.TrimSpace(r)
	return r == "" || r == "blank"
}

func setRow(rows []string, i int, r string) []string {
	for len(rows) <= i {
		rows = append(rows, "")
	}
	rows[i] = r
	return rows
}

func writeChanged(path string, b []byte) error {
	if old, err := os.ReadFile(path); err == nil && bytes.Equal(old, b) {
		return nil
	}
	return os.WriteFile(path, b, 0o644)
}
