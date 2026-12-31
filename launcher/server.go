package main

import (
	"context"
	"embed"
	"encoding/json"
	"io/fs"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"time"
)

//go:embed web
var webFiles embed.FS

func (a *App) routes(quit func()) http.Handler {
	mux := http.NewServeMux()
	sub, _ := fs.Sub(webFiles, "web")
	mux.Handle("/", http.FileServer(http.FS(sub)))

	// For a second start, which shows this launcher instead (hidden.go).
	mux.HandleFunc("/api/hello", func(w http.ResponseWriter, r *http.Request) { _, _ = w.Write([]byte(helloText)) })
	mux.HandleFunc("/api/state", func(w http.ResponseWriter, r *http.Request) {
		ui.Ping()
		writeJSON(w, a.State())
	})
	// Character preview: exports the textures on first use, then lists them.
	mux.HandleFunc("/api/preview", func(w http.ResponseWriter, r *http.Request) {
		id := r.URL.Query().Get("id")
		res := struct {
			State  string   `json:"state"`
			Images []string `json:"images"`
			Mesh   string   `json:"mesh"`
			Posed  string   `json:"posed"` // the same model standing with a wand, if it could be made
		}{State: previews.Ensure(a.settings.Get().GamePath)}
		if res.State == "ready" && validCharacter(id) {
			res.Images = previewImages(id)
			res.Mesh = previewMesh(id)
			if res.Mesh != "" {
				base, _, _ := splitCharID(id)
				wand := 1.0
				if c := findChar(base); c != nil {
					wand = wandScale(c.Voice)
				}
				res.Posed = posedMesh(res.Mesh, wand)
			}
		}
		writeJSON(w, res)
	})
	mux.HandleFunc("/preview/", servePreview)
	mux.HandleFunc("/api/voice", func(w http.ResponseWriter, r *http.Request) {
		q, s := r.URL.Query(), a.settings.Get()
		if !validCharacter(q.Get("id")) {
			http.NotFound(w, r)
			return
		}
		b, err := voiceSample(s.GamePath, s.Language, q.Get("id"), voiceStep(q.Get("voice")))
		if err != nil {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "audio/wav")
		_, _ = w.Write(b)
	})
	post := func(path string, fn func(body map[string]string) error) {
		mux.HandleFunc(path, func(w http.ResponseWriter, r *http.Request) {
			if r.Method != http.MethodPost {
				http.Error(w, "POST only", http.StatusMethodNotAllowed)
				return
			}
			// Only our own page may call the API: same origin, and a JSON
			// content type, which other websites cannot send without a CORS
			// preflight that we never answer.
			if r.Header.Get("Origin") != "http://"+r.Host || r.Header.Get("Content-Type") != "application/json" {
				http.Error(w, "forbidden", http.StatusForbidden)
				return
			}
			body := map[string]string{}
			_ = json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<16)).Decode(&body)
			if err := fn(body); err != nil {
				w.WriteHeader(http.StatusBadRequest)
				writeJSON(w, map[string]*Msg{"error": asMsg(err)})
				return
			}
			writeJSON(w, map[string]bool{"ok": true})
		})
	}
	// nothing new begins while the launcher replaces itself
	postIdle := func(path string, fn func(map[string]string) error) {
		post(path, func(b map[string]string) error {
			if updates.State().Installing {
				return E("update.busy")
			}
			return fn(b)
		})
	}
	post("/api/settings", func(b map[string]string) error {
		return a.settings.Update(func(s *Settings) {
			if v, ok := b["playerName"]; ok {
				s.PlayerName = v
			}
			if v, ok := b["gamePath"]; ok {
				s.GamePath = v
			}
			if v, ok := b["language"]; ok && languages[v] {
				s.Language = v
			}
			if v, ok := b["updateCheck"]; ok {
				s.NoUpdateCheck = v != "true"
			}
		})
	})
	post("/api/character", func(b map[string]string) error { return a.SetCharacter(b["character"], voiceStep(b["voice"])) })
	post("/api/lobbyCharacter", func(b map[string]string) error { return a.SetLobbyCharacter(b["character"], voiceStep(b["voice"])) })
	post("/api/ready", func(b map[string]string) error { return a.SetReady(b["ready"] == "true") })
	post("/api/refresh", func(b map[string]string) error { a.Refresh(); return nil })
	postIdle("/api/host", func(b map[string]string) error { return a.Host(b["name"], b["password"]) })
	postIdle("/api/join", func(b map[string]string) error { return a.Join(b["id"], b["password"]) })
	post("/api/leave", func(b map[string]string) error { a.Leave(); return nil })
	post("/api/start", func(b map[string]string) error { return a.Start() })
	post("/api/chat", func(b map[string]string) error { return a.Chat(b["text"]) })
	post("/api/kick", func(b map[string]string) error { return a.Kick() })
	post("/api/startPoint", func(b map[string]string) error { return a.SetStartPoint(b["start"]) })
	post("/api/deleteSave", func(b map[string]string) error { return a.DeleteSave(b["save"]) })
	post("/api/revive", func(b map[string]string) error { return a.SetRevive(b["allow"] == "true") })
	postIdle("/api/solo", func(b map[string]string) error { return a.StartSolo(b["start"]) })
	postIdle("/api/rejoin", func(b map[string]string) error { return a.Rejoin() })
	post("/api/relaunch", func(b map[string]string) error { return a.RelaunchGame() })
	post("/api/playAlone", func(b map[string]string) error { return a.PlayAlone() })
	post("/api/checkUpdate", func(b map[string]string) error { go updates.Check(context.Background()); return nil })
	post("/api/installUpdate", func(b map[string]string) error {
		if err := a.CanUpdate(); err != nil {
			return err
		}
		go func() {
			if updates.Install(context.Background(), restartArgs(os.Args[1:], version), a.CanUpdate) == nil {
				time.Sleep(300 * time.Millisecond)
				quit()
			}
		}()
		return nil
	})
	post("/api/retryModBuild", func(b map[string]string) error { mods.Retry(); return nil })
	post("/api/clearError", func(b map[string]string) error { a.ClearError(); return nil })
	post("/api/bye", func(b map[string]string) error { log.Println("ui: window closed"); ui.Bye(); return nil })
	post("/api/quit", func(b map[string]string) error {
		go func() { time.Sleep(200 * time.Millisecond); quit() }()
		return nil
	})
	// pickGame opens the Windows file dialog and returns the chosen game
	// folder; the page puts it into the input field.
	mux.HandleFunc("/api/pickGame", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.Header.Get("Origin") != "http://"+r.Host || r.Header.Get("Content-Type") != "application/json" {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		body := map[string]string{}
		_ = json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<12)).Decode(&body)
		title := cleanName(body["title"], 100)
		start := a.settings.Get().GamePath
		if start == "" {
			start = `C:\Program Files (x86)`
		}
		root, ok, err := pickGameFolder(title, start)
		if err != nil {
			w.WriteHeader(http.StatusBadRequest)
			writeJSON(w, map[string]*Msg{"error": M("err.generic", "detail", err.Error())})
			return
		}
		writeJSON(w, map[string]any{"path": root, "valid": ok && root != ""})
	})
	// (always this one folder: nothing of it comes from the page)
	post("/api/openLogs", func(b map[string]string) error {
		if err := exec.Command("explorer.exe", settingsDir()).Start(); err != nil {
			return E("err.generic", "detail", err.Error())
		}
		return nil
	})
	post("/api/detectGame", func(b map[string]string) error {
		if p := detectGamePath(); p != "" {
			return a.settings.Update(func(s *Settings) { s.GamePath = p })
		}
		return E("err.gameNotDetected")
	})
	return securityHeaders(mux)
}

// securityHeaders blocks DNS-rebinding (foreign hostnames pointing at
// 127.0.0.1), framing and any script that is not our own file.
func securityHeaders(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		host, _, err := net.SplitHostPort(r.Host)
		if err != nil || host != "127.0.0.1" {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		h := w.Header()
		h.Set("Content-Security-Policy", "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'")
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("X-Frame-Options", "DENY")
		h.Set("Referrer-Policy", "no-referrer")
		h.Set("Cross-Origin-Resource-Policy", "same-origin")
		if r.Header.Get("Sec-Fetch-Site") == "cross-site" && r.Header.Get("Sec-Fetch-Mode") != "navigate" {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	_ = json.NewEncoder(w).Encode(v)
}
