package main

import (
	"io"
	"log"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"golang.org/x/sys/windows"
)

// The launcher is a windows program without a console (build.ps1 links it
// with -H=windowsgui). What it has to say goes into launcher.log, into its
// page, or, before there is a page, into a message box.

// useParentConsole lets the command line options (-build-mod, the release
// tools) print into the terminal they were typed in. Redirected output
// (release.ps1) is already set and stays.
func useParentConsole() {
	if h, err := windows.GetStdHandle(windows.STD_OUTPUT_HANDLE); err == nil && h != 0 && h != windows.InvalidHandle {
		return
	}
	const attachParentProcess = ^uintptr(0)
	if r, _, _ := syscall.NewLazyDLL("kernel32.dll").NewProc("AttachConsole").Call(attachParentProcess); r == 0 {
		return
	}
	if f, err := os.OpenFile("CONOUT$", os.O_RDWR, 0); err == nil {
		os.Stdout, os.Stderr = f, f
		log.SetOutput(f)
	}
}

// fatal ends a launcher that could not start.
func fatal(what string, err error) {
	log.Printf("fatal: %s: %v", what, err)
	texts, ok := fatalTexts[windowsLanguage()]
	if !ok {
		texts = fatalTexts["en"]
	}
	msg := texts[what] + "\n\n" + err.Error()
	text, err1 := windows.UTF16PtrFromString(msg)
	title, err2 := windows.UTF16PtrFromString("HP2 Coop")
	if err1 == nil && err2 == nil {
		_, _ = windows.MessageBox(0, text, title, windows.MB_OK|windows.MB_ICONERROR|windows.MB_SETFOREGROUND)
	}
	os.Exit(1)
}

// The settings, and with them the language the player chose, may be what
// could not be read: the language of Windows counts here.
var fatalTexts = map[string]map[string]string{
	"en": {
		"settings": "The settings could not be read or saved.",
		"start":    "The launcher could not start.",
		"server":   "The launcher could not open its page on this PC.",
	},
	"de": {
		"settings": "Die Einstellungen konnten nicht gelesen oder gespeichert werden.",
		"start":    "Das Startprogramm konnte nicht starten.",
		"server":   "Das Startprogramm konnte seine Seite auf diesem PC nicht öffnen.",
	},
	"fr": {
		"settings": "Impossible de lire ou d'enregistrer les réglages.",
		"start":    "Le lanceur n'a pas pu démarrer.",
		"server":   "Le lanceur n'a pas pu ouvrir sa page sur ce PC.",
	},
	"es": {
		"settings": "No se han podido leer o guardar los ajustes.",
		"start":    "El launcher no ha podido iniciarse.",
		"server":   "El launcher no ha podido abrir su página en este PC.",
	},
	"it": {
		"settings": "Impossibile leggere o salvare le impostazioni.",
		"start":    "Il launcher non è riuscito ad avviarsi.",
		"server":   "Il launcher non è riuscito ad aprire la sua pagina su questo PC.",
	},
	"pl": {
		"settings": "Nie udało się odczytać lub zapisać ustawień.",
		"start":    "Nie udało się uruchomić launchera.",
		"server":   "Launcher nie mógł otworzyć swojej strony na tym komputerze.",
	},
	"pt": {
		"settings": "Não foi possível ler ou salvar as configurações.",
		"start":    "O launcher não pôde ser iniciado.",
		"server":   "O launcher não pôde abrir sua página neste PC.",
	},
	"nl": {
		"settings": "De instellingen konden niet worden gelezen of opgeslagen.",
		"start":    "De launcher kon niet starten.",
		"server":   "De launcher kon zijn pagina op deze pc niet openen.",
	},
	"zh": {
		"settings": "无法读取或保存设置。",
		"start":    "启动器无法启动。",
		"server":   "启动器无法在这台电脑上打开其页面。",
	},
}

// windowsLanguage: "de" for de-DE and so on, "" if Windows does not say.
func windowsLanguage() string {
	names, err := windows.GetUserPreferredUILanguages(windows.MUI_LANGUAGE_NAME)
	if err != nil || len(names) == 0 {
		return ""
	}
	lang, _, _ := strings.Cut(strings.ToLower(names[0]), "-")
	return lang
}

// runningFile holds the page address of the launcher that is running. With
// no console to be seen, a launcher whose window was closed during a game
// (it carries the connection, so it stays) is reached by starting it again.
func runningFile() string {
	return filepath.Join(settingsDir(), "running"+profileSuffix+".txt")
}

// runningLauncher returns the page address of a launcher of this profile
// that already runs, or "".
func runningLauncher() string {
	b, err := os.ReadFile(runningFile())
	if err != nil {
		return ""
	}
	addr := strings.TrimSpace(string(b))
	u, err := url.Parse(addr)
	if err != nil || u.Scheme != "http" || u.Hostname() != "127.0.0.1" || u.Port() == "" || u.Path != "/" || u.RawQuery != "" {
		return ""
	}
	c := &http.Client{Timeout: time.Second}
	res, err := c.Get(addr + "api/hello")
	if err != nil {
		return ""
	}
	defer res.Body.Close()
	who, _ := io.ReadAll(io.LimitReader(res.Body, 64))
	if res.StatusCode != http.StatusOK || string(who) != helloText {
		return "" // another program got that port
	}
	return addr
}

const helloText = "HP2 Coop Launcher"
