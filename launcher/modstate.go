package main

import (
	"context"
	"log"
	"os"
	"sync"
)

// modBuilder runs BuildMod in the background when the mod in the chosen
// game folder is missing or out of date (first start, new game folder,
// new launcher version). Game starts wait until it is done.
type modBuilder struct {
	mu      sync.Mutex
	root    string // game folder of the current/last run
	running bool
	state   string // "" | working | ready | failed
	step    string
	done    int
	total   int
	err     *Msg
}

// ModBuildState is shown in the UI.
type ModBuildState struct {
	State string `json:"state"` // ready | working | failed | waiting
	Step  string `json:"step,omitempty"`
	Done  int    `json:"done,omitempty"`
	Total int    `json:"total,omitempty"`
	Error *Msg   `json:"error,omitempty"`
}

var mods modBuilder

// Ensure starts a build if needed. gameRunning: a game from this launcher
// is running, so files are in use; the build waits.
func (mb *modBuilder) Ensure(gameRoot string, gameRunning bool) ModBuildState {
	mb.mu.Lock()
	defer mb.mu.Unlock()
	if !gameReady(gameRoot) {
		return ModBuildState{State: "ready"}
	}
	if mb.running {
		return mb.snapshot()
	}
	if mb.root == gameRoot && mb.state == "failed" {
		return mb.snapshot()
	}
	if mb.root == gameRoot && mb.state == "ready" {
		return mb.snapshot()
	}
	if modUpToDate(gameRoot) {
		mb.root, mb.state = gameRoot, "ready"
		return mb.snapshot()
	}
	if gameRunning {
		return ModBuildState{State: "waiting"}
	}
	mb.root, mb.running, mb.state, mb.step, mb.done, mb.total, mb.err = gameRoot, true, "working", "start", 0, 0, nil
	go mb.run(gameRoot)
	return mb.snapshot()
}

func (mb *modBuilder) snapshot() ModBuildState {
	return ModBuildState{State: mb.state, Step: mb.step, Done: mb.done, Total: mb.total, Error: mb.err}
}

func (mb *modBuilder) run(gameRoot string) {
	log.Printf("mod build: starting for %s", gameRoot)
	err := BuildMod(context.Background(), gameRoot, func(step string, done, total int) {
		mb.mu.Lock()
		mb.step, mb.done, mb.total = step, done, total
		mb.mu.Unlock()
	})
	mb.mu.Lock()
	defer mb.mu.Unlock()
	mb.running = false
	if err != nil {
		log.Printf("mod build failed: %v", err)
		mb.state, mb.err = "failed", asMsg(err)
		return
	}
	log.Printf("mod build: done")
	mb.state = "ready"
}

// Retry forgets a failed build so the next Ensure tries again.
func (mb *modBuilder) Retry() {
	mb.mu.Lock()
	if !mb.running && mb.state == "failed" {
		mb.state, mb.root = "", ""
	}
	mb.mu.Unlock()
}

// modNotReady: why no game can start with the mod now, nil if it can. An older
// build that is complete will do (the stamp is written last).
func modNotReady(gameRoot string) error {
	if mods.Busy() {
		return E("err.modBuilding")
	}
	if _, err := os.Stat(stampFile(gameRoot)); err != nil {
		return E("err.modMissing")
	}
	return nil
}

// Busy is true while a build runs: the game must not be started then.
func (mb *modBuilder) Busy() bool {
	mb.mu.Lock()
	defer mb.mu.Unlock()
	return mb.running
}
