package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"unicode"

	"github.com/nbd-wtf/go-nostr"
)

// Settings are stored per Windows user in %APPDATA%\HP2CoopLauncher\settings.json.
type Settings struct {
	PlayerName string `json:"playerName"`
	GamePath   string `json:"gamePath"`
	Character  string `json:"character"`
	Voice      int    `json:"voice,omitempty"` // half tones above or below the character's own voice
	Language   string `json:"language"`        // UI language, default English
	// Nostr identity of this launcher. Only used to sign lobby/signaling
	// messages; it is not tied to any account.
	SecretKey string `json:"secretKey"`
	// Optional extra ICE servers (e.g. a TURN relay) for hard NATs.
	ExtraICE []ICEServer `json:"extraIce,omitempty"`
	// Do not ask GitHub for a newer launcher at start.
	NoUpdateCheck bool `json:"noUpdateCheck,omitempty"`
}

type ICEServer struct {
	URLs       []string `json:"urls"`
	Username   string   `json:"username,omitempty"`
	Credential string   `json:"credential,omitempty"`
}

// profileSuffix separates settings when two launchers run on one PC.
var profileSuffix = ""

type settingsStore struct {
	mu   sync.Mutex
	path string
	s    Settings
}

func settingsDir() string {
	dir, err := os.UserConfigDir()
	if err != nil {
		dir = "."
	}
	return filepath.Join(dir, "HP2CoopLauncher")
}

func loadSettings() (*settingsStore, error) {
	st := &settingsStore{path: filepath.Join(settingsDir(), "settings"+profileSuffix+".json")}
	if b, err := os.ReadFile(st.path); err == nil {
		_ = json.Unmarshal(b, &st.s)
	}
	changed := false
	if st.s.SecretKey == "" {
		st.s.SecretKey = nostr.GeneratePrivateKey()
		changed = true
	}
	if st.s.Language == "" {
		st.s.Language = "en"
		if l := windowsLanguage(); languages[l] {
			st.s.Language = l
		}
		changed = true
	}
	if st.s.Character == "" || !validCharacter(st.s.Character) {
		st.s.Character = "harry"
		changed = true
	}
	st.s.Voice = cleanVoice(st.s.Voice)
	if st.s.GamePath == "" {
		if p := detectGamePath(); p != "" {
			st.s.GamePath = p
			changed = true
		}
	}
	if changed {
		if err := st.saveLocked(); err != nil {
			return st, err
		}
	}
	return st, nil
}

func (st *settingsStore) Get() Settings {
	st.mu.Lock()
	defer st.mu.Unlock()
	return st.s
}

func (st *settingsStore) Update(fn func(*Settings)) error {
	st.mu.Lock()
	defer st.mu.Unlock()
	fn(&st.s)
	st.s.PlayerName = cleanName(st.s.PlayerName, 20)
	return st.saveLocked()
}

func (st *settingsStore) saveLocked() error {
	if err := os.MkdirAll(filepath.Dir(st.path), 0o755); err != nil {
		return err
	}
	b, _ := json.MarshalIndent(st.s, "", "  ")
	return os.WriteFile(st.path, b, 0o600)
}

// hiddenRune: control characters, line breaks, and what cannot be seen or
// turns the direction of the text around it.
func hiddenRune(r rune) bool {
	return unicode.In(r, unicode.Cc, unicode.Cf, unicode.Zl, unicode.Zp)
}

// cleanName keeps names safe for INI files and the lobby list.
func cleanName(s string, max int) string {
	var b strings.Builder
	for _, r := range strings.TrimSpace(s) {
		if hiddenRune(r) || r == '=' || r == '[' || r == ']' || r == '"' || r == '\\' || r == '|' {
			continue
		}
		b.WriteRune(r)
	}
	out := []rune(b.String())
	if len(out) > max {
		out = out[:max]
	}
	return string(out)
}
