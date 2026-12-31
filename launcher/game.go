package main

import (
	"fmt"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"unicode/utf16"

	"golang.org/x/sys/windows"

	"golang.org/x/text/encoding/charmap"
)

const defaultMap = "PrivetDr.unr"

// emptyMap: the game's own start-up map, nothing but a floor.
const emptyMap = "startup.unr"

// The games run from the launcher's own instances (instance.go): the host
// uses P1, the joining player P2.
func sandboxExe(gameRoot, player string) string {
	return filepath.Join(instanceDir(gameRoot, player), "System", "game.exe")
}

// isGameRoot: a game folder with M212 installed (its compiler, its shared
// package and its mod folder support are needed).
func isGameRoot(dir string) bool {
	if dir == "" {
		return false
	}
	for _, f := range []string{"game.exe", "UCC.exe", "M212Share.u", "Core.dll"} {
		if _, err := os.Stat(filepath.Join(dir, "System", f)); err != nil {
			return false
		}
	}
	return true
}

// detectGamePath looks next to the launcher first, so players can just drop
// HP2Coop.exe into their game folder.
func detectGamePath() string {
	var candidates []string
	if exe, err := os.Executable(); err == nil {
		d := filepath.Dir(exe)
		candidates = append(candidates, d, filepath.Dir(d))
	}
	if wd, err := os.Getwd(); err == nil {
		candidates = append(candidates, wd, filepath.Dir(wd))
	}
	candidates = append(candidates,
		`C:\Program Files (x86)\Harry Potter\Chamber of Secrets`,
		`C:\Program Files (x86)\EA GAMES\Harry Potter and the Chamber of Secrets`,
	)
	// (its folder is named in the language of the game)
	for _, pf := range []string{os.Getenv("ProgramFiles(x86)"), os.Getenv("ProgramFiles")} {
		for _, ea := range []string{"EA GAMES", "Electronic Arts"} {
			if pf == "" {
				continue
			}
			dirs, _ := os.ReadDir(filepath.Join(pf, ea))
			for _, d := range dirs {
				candidates = append(candidates, filepath.Join(pf, ea, d.Name()))
			}
		}
	}
	for _, c := range candidates {
		if isGameRoot(c) {
			return c
		}
	}
	return ""
}

func documentsDirs() []string {
	seen := map[string]bool{}
	var out []string
	add := func(p string) {
		if p != "" && !seen[strings.ToLower(p)] {
			seen[strings.ToLower(p)] = true
			out = append(out, p)
		}
	}
	if p, err := windows.KnownFolderPath(windows.FOLDERID_Documents, 0); err == nil {
		add(p)
	}
	if home, err := os.UserHomeDir(); err == nil {
		add(filepath.Join(home, "Documents"))
	}
	return out
}

type coopIni struct {
	Host       string
	Port       int
	PlayerName string
	WasHost    bool
	Character  string
	// PeerCharacter is the other player's lobby choice, for showing their
	// puppet with the right model.
	PeerCharacter string
	// Voice, PeerVoice: half tones above or below the character's own voice.
	Voice, PeerVoice int
	// VoiceMe, VoiceMate: the sound packages for them are there (voices.go).
	VoiceMe, VoiceMate bool
	PeerName           string // shown while the game waits for the partner's first join
	Solo               bool   // no co-op session: normal single-player game
	Rejoin             bool   // back into a running game: the mod gets the progress from the host
	// The mod sets state and progress once, then reloads the map so that the
	// level matches the chapter.
	gameStart
	Lang     string // launcher language; decides the game and mod text language
	NoRevive bool   // host switched reviving with a spell off
	// FollowMaps: the maps of our own Maps folder the partner may take us
	// to (comma list, caps); the mod follows no other map.
	FollowMaps string
}

// followMaps lists the maps in the game's Maps folder a partner may take
// us to: plain names only, not the engine's start and menu maps.
func followMaps(gamePath string) string {
	entries, err := os.ReadDir(filepath.Join(gamePath, "Maps"))
	if err != nil {
		return ""
	}
	var names []string
	for _, e := range entries {
		n := strings.TrimSuffix(e.Name(), filepath.Ext(e.Name()))
		if !strings.EqualFold(filepath.Ext(e.Name()), ".unr") || e.IsDir() || !mapNameRe.MatchString(n) {
			continue
		}
		switch strings.ToUpper(n) {
		case "ENTRY", "STARTUP":
			continue
		}
		names = append(names, strings.ToUpper(n))
	}
	return strings.Join(names, ",")
}

func cardList(ids []int) string {
	var s []string
	for _, id := range ids {
		s = append(s, itoa(id))
	}
	return strings.Join(s, ",")
}

func boolStr(b bool) string {
	if b {
		return "True"
	}
	return "False"
}

func writeCoopIni(path string, c coopIni) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	// both games count loads and saves from here (CoopExtSession); one
	// started again does not know where the other one is
	world, ownSave := 1, 0
	if c.Rejoin {
		world, ownSave = 0, -1
	}
	content := fmt.Sprintf("[HGame.CoopManager]\r\nLastHost=%s\r\nLastPort=%d\r\nPlayerName=%s\r\nbSessionActive=%s\r\nbWasHost=%s\r\nbShowDebug=False\r\nCharacter=%s\r\nRemoteCharacter=%s\r\nVoice=%d\r\nRemoteVoice=%d\r\nbVoiceMe=%s\r\nbVoiceMate=%s\r\nStartGState=%s\r\nStartSpells=%s\r\nbLoopbackOnly=True\r\nbAllowRevive=%s\r\nFollowMaps=%s\r\n[HP2CoopExt.CoopExtProgress]\r\nStartCards=%s\r\nStartBeans=%d\r\nStartPoints=%d\r\nbStartBicorn=%s\r\nbFetch=%s\r\n[HP2CoopExt.CoopExtSession]\r\nWorldNo=%d\r\nOwnSave=%d\r\nbHasSave=%s\r\n[HP2CoopExt.CoopExtRejoin]\r\nbNoSave=%s\r\nStartPartner=%s\r\n[HP2CoopExt.CoopExtHud]\r\nNativeFont=%s\r\n[HP2CoopExt.CoopExtCheck]\r\nbOn=%s\r\nSlowFps=%d\r\nbBreakLink=%s\r\n[HP2CoopExt.CoopExtPlayTest]\r\nbOn=%s\r\n",
		c.Host, c.Port, c.PlayerName, boolStr(!c.Solo), boolStr(c.WasHost), c.Character, c.PeerCharacter, c.Voice, c.PeerVoice, boolStr(c.VoiceMe), boolStr(c.VoiceMate), c.GState, strings.Join(c.Spells, ","), boolStr(!c.NoRevive), c.FollowMaps,
		cardList(c.Cards), c.Beans, c.Points, boolStr(c.Bicorn), boolStr(c.Rejoin), world, ownSave, boolStr(c.GState == "LOADSAVE"), boolStr(c.Rejoin && c.GState == ""), cleanName(c.PeerName, 20), nativeFont[c.Lang], boolStr(syncCheck), slowFPS, boolStr(breakLink), boolStr(playTest))
	return writeGameFile(path, content)
}

// writeGameFile writes an INI or localization file. The game reads
// Windows-1252 (umlauts in names and texts) or, with a byte order mark,
// UTF-16: used when the content has letters Windows-1252 lacks (Chinese).
func writeGameFile(path, content string) error {
	return os.WriteFile(path, gameFileBytes(content), 0o644)
}

func gameFileBytes(content string) []byte {
	if enc, err := charmap.Windows1252.NewEncoder().String(content); err == nil {
		return []byte(enc)
	}
	u := utf16.Encode([]rune(content))
	b := make([]byte, 2, 2+2*len(u))
	b[0], b[1] = 0xFF, 0xFE
	for _, c := range u {
		b = append(b, byte(c), byte(c>>8))
	}
	return b
}

// gameFileText decodes a file written by writeGameFile.
func gameFileText(b []byte) string {
	if len(b) >= 2 && b[0] == 0xFF && b[1] == 0xFE {
		u := make([]uint16, (len(b)-2)/2)
		for i := range u {
			u[i] = uint16(b[2+2*i]) | uint16(b[3+2*i])<<8
		}
		return string(utf16.Decode(u))
	}
	s, _ := charmap.Windows1252.NewDecoder().String(string(b))
	return s
}

// Unreal localization file extensions per language, most likely first.
// "int" is the engine's English.
var gameLangExt = map[string][]string{
	"en": {"int"},
	"de": {"ger", "det"},
	"fr": {"fre", "frt"},
	"es": {"spa", "est", "esp"},
	"it": {"ita", "itt"},
	"pl": {"pol"},
	"pt": {"por", "ptb", "bra"},
	"nl": {"dut", "nld"},
}

// The game's language setting selects the text (System\HPMenu.<ext> etc.)
// and the speech file Sounds\AllDialog.<EXT>_uax (English: AllDialog.uax).
// Text and speech are chosen separately: when the text language has no
// speech, the installed speech is added as an extra search path, so no voices
// go missing.
func hasText(sysDir, ext string) bool {
	_, err := os.Stat(filepath.Join(sysDir, "HPMenu."+ext))
	return err == nil
}

func soundsDir(sysDir string) string { return filepath.Join(filepath.Dir(sysDir), "Sounds") }

func hasSpeech(sysDir, ext string) bool {
	name := "AllDialog." + strings.ToUpper(ext) + "_uax"
	if ext == "int" {
		name = "AllDialog.uax"
	}
	entries, err := os.ReadDir(soundsDir(sysDir))
	if err != nil {
		return false
	}
	for _, e := range entries {
		if strings.EqualFold(e.Name(), name) {
			return true
		}
	}
	return false
}

// installedLanguage is the language of the installed speech, e.g. "ger" for
// a German copy. "" if it cannot be determined.
func installedLanguage(sysDir string) string {
	entries, err := os.ReadDir(soundsDir(sysDir))
	if err != nil {
		return ""
	}
	for _, e := range entries {
		n := strings.ToLower(e.Name())
		if n == "alldialog.uax" {
			return "int"
		}
		if strings.HasPrefix(n, "alldialog.") && strings.HasSuffix(n, "_uax") {
			return strings.TrimSuffix(strings.TrimPrefix(n, "alldialog."), "_uax")
		}
	}
	return ""
}

// gameLanguage picks the in-game text language: the launcher language if
// the game has its text, otherwise English, otherwise the installed
// language, otherwise any language with text. "" = leave the setting alone.
func gameLanguage(sysDir, lang string) string {
	try := append([]string{}, gameLangExt[lang]...)
	try = append(try, "int")
	if inst := installedLanguage(sysDir); inst != "" {
		try = append(try, inst)
	}
	for _, l := range []string{"de", "fr", "es", "it", "pl", "pt", "nl"} {
		try = append(try, gameLangExt[l]...)
	}
	for _, ext := range try {
		if hasText(sysDir, ext) {
			return ext
		}
	}
	return ""
}

// speechFor is the speech to use with text language ext: its own if the
// game has it, otherwise the installed speech.
func speechFor(sysDir, ext string) string {
	if hasSpeech(sysDir, ext) {
		return ext
	}
	if inst := installedLanguage(sysDir); inst != "" {
		return inst
	}
	return ext
}

// setGameLanguage writes Language=<ext> into [Engine.Engine] of the
// sandbox's Default.ini and, when the speech is in another language, a
// search path for that speech file into [Core.System].
// M212 regenerates Game.ini on every start and drops overrides there, so the
// effective values are the ones in Default.ini of this sandbox copy.
func setGameLanguage(sysDir, ext, speech string) error {
	path := filepath.Join(sysDir, "Default.ini")
	b, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	extraPath := ""
	if speech != ext && speech != "int" {
		extraPath = "Paths=../Sounds/*." + strings.ToUpper(speech) + "_uax"
	}
	lines := strings.Split(strings.ReplaceAll(string(b), "\r\n", "\n"), "\n")
	section, done := "", false
	out := make([]string, 0, len(lines)+2)
	for _, ln := range lines {
		t := strings.TrimSpace(ln)
		low := strings.ToLower(t)
		if strings.HasPrefix(t, "[") {
			if strings.EqualFold(section, "[Engine.Engine]") && !done {
				out = append(out, "Language="+ext)
				done = true
			}
			section = t
			out = append(out, ln)
			if strings.EqualFold(section, "[Engine.Engine]") && !done {
				out = append(out, "Language="+ext)
				done = true
			}
			continue
		}
		if strings.EqualFold(section, "[Engine.Engine]") && strings.HasPrefix(low, "language=") {
			continue // replaced by the line written after the header
		}
		if strings.EqualFold(section, "[Core.System]") {
			// our own speech path from an earlier start
			if strings.HasPrefix(low, "paths=../sounds/*.") && strings.HasSuffix(low, "_uax") {
				continue
			}
			out = append(out, ln)
			if low == "paths=../sounds/*.uax" && extraPath != "" {
				out = append(out, extraPath)
			}
			continue
		}
		out = append(out, ln)
	}
	if !done {
		out = append(out, "[Engine.Engine]", "Language="+ext)
	}
	return os.WriteFile(path, []byte(strings.Join(out, "\r\n")), 0o644)
}

// configuredLanguage is the text language set in the sandbox's Default.ini
// ([Engine.Engine] Language=), "int" if none or unusable.
func configuredLanguage(sysDir string) string {
	b, err := os.ReadFile(filepath.Join(sysDir, "Default.ini"))
	if err != nil {
		return "int"
	}
	section, ext := "", "int"
	for _, ln := range strings.Split(strings.ReplaceAll(string(b), "\r\n", "\n"), "\n") {
		t := strings.TrimSpace(ln)
		if strings.HasPrefix(t, "[") {
			section = t
			continue
		}
		if strings.EqualFold(section, "[Engine.Engine]") && strings.HasPrefix(strings.ToLower(t), "language=") {
			if v := strings.ToLower(strings.TrimSpace(t[len("language="):])); validLangExt(v) {
				ext = v
			}
		}
	}
	return ext
}

type gameRunner struct {
	mu       sync.Mutex // (never held for long: the page asks Running all the time)
	starting bool
	cmd      *exec.Cmd
	done     chan struct{}
}

func (g *gameRunner) Running() bool {
	g.mu.Lock()
	defer g.mu.Unlock()
	return g.cmd != nil || g.starting
}

// Start writes the co-op session INI for the given sandbox and launches it.
// onExit is called when the game process ends.
func (g *gameRunner) Start(gameRoot, player string, ini coopIni, onExit func()) error {
	g.mu.Lock()
	if g.cmd != nil || g.starting {
		g.mu.Unlock()
		return E("err.gameAlreadyRunning")
	}
	g.starting = true
	g.mu.Unlock()
	defer func() {
		g.mu.Lock()
		g.starting = false
		g.mu.Unlock()
	}()
	sysDir, err := ensureInstance(gameRoot, player, true)
	if err != nil {
		log.Printf("instance %s: %v", player, err)
		return E("err.instance", "path", instanceDir(gameRoot, player))
	}
	exe := filepath.Join(sysDir, "game.exe")
	if _, err := os.Stat(exe); err != nil {
		return E("err.gameExeMissing", "path", exe)
	}
	ext := gameLanguage(sysDir, ini.Lang)
	if ext != "" {
		if err := setGameLanguage(sysDir, ext, speechFor(sysDir, ext)); err != nil {
			log.Println("could not set game language:", err)
			ext = ""
		}
	}
	if ext == "" {
		ext = configuredLanguage(sysDir)
	}
	ini.makeVoices(sysDir, ext)
	if err := writeCoopIni(filepath.Join(sysDir, "HP2Coop.ini"), ini); err != nil {
		return err
	}
	// The mod's texts go into the file of the language the game really uses.
	if err := writeGameTexts(sysDir, ext, ini.Lang); err != nil {
		log.Println("could not write the mod texts:", err)
	}
	for _, docs := range documentsDirs() {
		dir := filepath.Join(docs, "HP2Coop-"+player)
		_ = writeCoopIni(filepath.Join(dir, "HP2Coop.ini"), ini)
		_ = os.Remove(filepath.Join(dir, "Running.ini"))
		// the log of the game before this one, to look at if it broke off
		_ = os.Rename(filepath.Join(dir, "Game"+player+".log"), filepath.Join(dir, "Game"+player+"-before.log"))
	}
	settleMapStates(player)
	// only one from a save goes on with what was left behind
	if ini.GState != "LOADSAVE" {
		forgetMapStates(player)
	}
	// The map must be the first argument, otherwise the engine ignores it
	// and loads the empty Startup map.
	mapFile := ini.Map
	if mapFile == "" {
		mapFile = defaultMap
	}
	// -MULTIHOME binds every game socket to 127.0.0.1: the co-op port is then
	// unreachable from the network, whatever the firewall allows. All co-op
	// traffic goes through the launcher's encrypted link on 127.0.0.1.
	cmd := exec.Command(exe, mapFile, "-NEWWINDOW", "-NOFRONTEND", "-MULTIHOME=127.0.0.1",
		"INI=Game.ini", "USERINI=User.ini", "LOG=Game"+player+".log")
	cmd.Args[0] = filepath.Base(exe) // the engine splits at the spaces of a path (runUCC)
	cmd.Dir = sysDir
	if err := cmd.Start(); err != nil {
		return err
	}
	done := make(chan struct{})
	g.mu.Lock()
	g.cmd, g.done = cmd, done
	g.mu.Unlock()
	go func() {
		if err := cmd.Wait(); err != nil {
			log.Println("game "+player+" ended:", err)
		} else {
			log.Println("game " + player + " ended")
		}
		settleMapStates(player)
		g.mu.Lock()
		g.cmd = nil
		g.mu.Unlock()
		close(done)
		if onExit != nil {
			onExit()
		}
	}()
	return nil
}

func (g *gameRunner) Stop() {
	g.mu.Lock()
	cmd := g.cmd
	g.mu.Unlock()
	if cmd != nil && cmd.Process != nil {
		_ = cmd.Process.Kill()
	}
}
