package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"
)

var version = "dev"

func main() {
	profile := flag.String("profile", "", "separate settings profile (for testing two launchers on one PC)")
	noBrowser := flag.Bool("no-browser", false, "do not open the UI window")
	buildMod := flag.String("build-mod", "", "build the game-side mod (HGame.u, Draconia) for this game folder and exit")
	genKey := flag.String("gen-release-key", "", "maintainer: write a new password-protected release key file and print its public key")
	protectKey := flag.String("protect-release-key", "", "maintainer: encrypt a plain release key file with a password")
	signExe := flag.String("sign-release", "", "maintainer: write latest.json for this exe (with -key, -release-version, -out)")
	keyFile := flag.String("key", "", "maintainer: release key file")
	relVer := flag.String("release-version", "", "maintainer: version of the signed exe (x.y.z)")
	outFile := flag.String("out", "latest.json", "maintainer: where latest.json goes")
	updatedFrom := flag.String("updated-from", "", "set by the updater: the version this launcher replaced")
	netFaultSpec := flag.String("net-fault", "", "test: make the connection bad: delay ms,jitter ms,loss percent")
	flag.BoolVar(&syncCheck, "sync-check", false, "test: the games compare themselves and log what differs")
	flag.IntVar(&slowFPS, "test-fps", 0, "test: slow our game down to about this many frames a second")
	flag.BoolVar(&playTest, "test-play", false, "test: the game opens a chest, collects and fights by itself")
	flag.BoolVar(&breakLink, "test-break", false, "test: the game starts its connection over, then falls silent")
	flag.Parse()
	if *netFaultSpec != "" {
		f, err := parseNetFault(*netFaultSpec)
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(2)
		}
		testFault = f
		syncCheck = true
	}
	updates.SetUpdatedFrom(*updatedFrom)
	if *genKey != "" || *protectKey != "" || *signExe != "" || *buildMod != "" {
		useParentConsole()
	}

	if *genKey != "" || *protectKey != "" || *signExe != "" {
		var err error
		switch {
		case *genKey != "":
			err = genReleaseKey(*genKey)
		case *protectKey != "":
			err = protectReleaseKey(*protectKey)
		default:
			err = signRelease(*keyFile, *signExe, *relVer, *outFile)
		}
		if err != nil {
			fmt.Fprintln(os.Stderr, "error:", err)
			os.Exit(1)
		}
		return
	}

	if *buildMod != "" {
		log.SetFlags(0)
		err := BuildMod(context.Background(), *buildMod, func(step string, done, total int) {
			if total == 0 || done == total {
				fmt.Printf("%s %d/%d\n", step, done, total)
			}
		})
		if err != nil {
			fmt.Fprintln(os.Stderr, "build failed:", err)
			os.Exit(1)
		}
		fmt.Println("mod built")
		return
	}

	if *profile != "" {
		profileSuffix = "-" + cleanName(*profile, 20)
	}

	logPath := filepath.Join(settingsDir(), "launcher"+profileSuffix+".log")
	_ = os.MkdirAll(settingsDir(), 0o755)
	if f, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644); err == nil {
		log.SetOutput(f)
		defer f.Close()
	}
	// Started again while one runs: show that one. Not after an update: the
	// launcher it replaced is still closing.
	if *updatedFrom == "" && !*noBrowser {
		if page := runningLauncher(); page != "" {
			log.Println("already running: showing its window")
			openUI(page)
			return
		}
	}
	log.Printf("HP2 Coop Launcher %s starting", version)
	go cleanupOldExe()

	st, err := loadSettings()
	if err != nil {
		fatal("Could not save settings: %v", err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	app, err := newApp(ctx, st)
	if err != nil {
		fatal("Startup failed: %v", err)
	}
	app.Refresh()
	// At start, then every 30 minutes, so an open launcher offers a new version soon.
	go func() {
		tick := time.NewTicker(30 * time.Minute)
		defer tick.Stop()
		for {
			if !st.Get().NoUpdateCheck {
				updates.Check(ctx)
			}
			select {
			case <-ctx.Done():
				return
			case <-tick.C:
			}
		}
	}()

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		fatal("Could not start the local server: %v", err)
	}
	url := "http://" + ln.Addr().String() + "/"
	srv := &http.Server{Handler: app.routes(cancel)}
	go func() { _ = srv.Serve(ln) }()

	log.Println("page:", url)
	if !*noBrowser {
		if err := os.WriteFile(runningFile(), []byte(url), 0o600); err != nil {
			log.Println("running file:", err)
		}
		ui.Open()
		openUI(url)
		go watchUI(ctx, app, cancel) // closing the window ends the launcher
	}

	sig := make(chan os.Signal, 1)
	signal.Notify(sig, os.Interrupt, syscall.SIGTERM) // Ctrl+C (-no-browser in a terminal)
	select {
	case <-ctx.Done():
	case <-sig:
	}
	app.Leave()
	_ = srv.Close()
}

// openUI opens the page as an app window in Edge (always installed on
// Windows 10/11) and falls back to the default browser.
func openUI(url string) {
	for _, edge := range []string{
		filepath.Join(os.Getenv("ProgramFiles(x86)"), `Microsoft\Edge\Application\msedge.exe`),
		filepath.Join(os.Getenv("ProgramFiles"), `Microsoft\Edge\Application\msedge.exe`),
	} {
		if _, err := os.Stat(edge); err == nil {
			if exec.Command(edge, "--app="+url, "--window-size=1000,720").Start() == nil {
				return
			}
		}
	}
	_ = exec.Command("rundll32", "url.dll,FileProtocolHandler", url).Start()
}
