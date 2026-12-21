package main

import (
	"fmt"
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
func fatal(format string, args ...any) {
	msg := fmt.Sprintf(format, args...)
	log.Println(msg)
	text, err1 := windows.UTF16PtrFromString(msg)
	title, err2 := windows.UTF16PtrFromString("HP2 Coop")
	if err1 == nil && err2 == nil {
		_, _ = windows.MessageBox(0, text, title, windows.MB_OK|windows.MB_ICONERROR|windows.MB_SETFOREGROUND)
	}
	os.Exit(1)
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
