package main

import (
	"context"
	"sync"
	"time"
)

// uiWatch ends the launcher once its window is gone. The page polls
// /api/state every second and says goodbye when it closes; a minimised window
// may be throttled to one poll a minute, so without a goodbye we wait longer.
// Only a running game keeps it alive (the launcher carries the co-op
// connection); once the game is closed too, the launcher leaves any lobby and
// ends (App.Quit; a guest can rejoin a started game). Nobody can use a lobby without the window anyway.
type uiWatch struct {
	mu   sync.Mutex
	open time.Time // when the window was asked for
	seen bool
	last time.Time
	bye  time.Time
}

var ui uiWatch

const (
	uiByeGrace   = 5 * time.Second
	uiSilentQuit = 3 * time.Minute
	uiNeverCame  = 5 * time.Minute // no window at all: nobody could end us
)

func (u *uiWatch) Open() {
	u.mu.Lock()
	u.open = time.Now()
	u.mu.Unlock()
}

func (u *uiWatch) Ping() {
	u.mu.Lock()
	u.seen, u.last = true, time.Now()
	u.mu.Unlock()
}

func (u *uiWatch) Bye() {
	u.mu.Lock()
	u.bye = time.Now()
	u.mu.Unlock()
}

// gone reports whether the window has been closed.
func (u *uiWatch) gone(now time.Time) bool {
	u.mu.Lock()
	defer u.mu.Unlock()
	if !u.seen {
		return !u.open.IsZero() && now.Sub(u.open) > uiNeverCame
	}
	if !u.bye.IsZero() && !u.last.After(u.bye) && now.Sub(u.bye) > uiByeGrace {
		return true // closed (a reload would have polled again)
	}
	return now.Sub(u.last) > uiSilentQuit
}

// Busy: a game started by this launcher is still running.
func (a *App) Busy() bool {
	return a.game.Running()
}

func watchUI(ctx context.Context, a *App, quit func()) {
	t := time.NewTicker(2 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case now := <-t.C:
			if ui.gone(now) && !a.Busy() {
				quit()
				return
			}
		}
	}
}
