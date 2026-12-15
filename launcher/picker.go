package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
)

// pickerScript shows the standard Windows "Open" dialog. The user selects
// any file in the game folder (e.g. Game.exe); the launcher finds the game
// root from there. The script is a constant: the only input (the dialog
// title) is passed through an environment variable, never spliced into code.
const pickerScript = `
Add-Type -AssemblyName System.Windows.Forms
$owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false }
$d = New-Object System.Windows.Forms.OpenFileDialog
$d.Title = $env:HP2COOP_PICK_TITLE
$d.Filter = "Harry Potter 2 (Game.exe)|Game.exe;game.exe|*.exe|*.exe"
$d.CheckFileExists = $true
$d.Multiselect = $false
if ($env:HP2COOP_PICK_DIR -and (Test-Path -LiteralPath $env:HP2COOP_PICK_DIR)) { $d.InitialDirectory = $env:HP2COOP_PICK_DIR }
if ($d.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) { [Console]::Out.Write($d.FileName) }
`

// pickGameFolder opens the dialog and returns the detected game root, or ""
// if the dialog was cancelled. ok=false means a file was chosen but it is not
// inside a game folder with the co-op mod.
func pickGameFolder(title, startDir string) (root string, ok bool, err error) {
	cmd := exec.Command("powershell.exe", "-NoProfile", "-NonInteractive", "-STA", "-ExecutionPolicy", "Bypass", "-Command", pickerScript)
	cmd.Env = append(os.Environ(), "HP2COOP_PICK_TITLE="+title, "HP2COOP_PICK_DIR="+startDir)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	out, err := cmd.Output()
	if err != nil {
		return "", false, err
	}
	file := strings.TrimSpace(string(out))
	if file == "" {
		return "", true, nil // cancelled
	}
	// Walk up from the chosen file: Game.exe may sit in the root, in System
	// or in HP2CoopLauncher\P1\System.
	dir := filepath.Dir(file)
	for i := 0; i < 4 && dir != ""; i++ {
		if isGameRoot(dir) {
			return dir, true, nil
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			break
		}
		dir = parent
	}
	return filepath.Dir(file), false, nil
}
