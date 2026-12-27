package main

import (
	"testing"
	"time"
)

func TestEndedWhileLoading(t *testing.T) {
	now := time.Now()
	r := &room{}
	if r.endedWhileLoading(now) {
		t.Error("a game that was not loading is started again")
	}
	r.loading = now.Add(-5 * time.Second)
	if !r.endedWhileLoading(now) {
		t.Error("a game that ended while loading is not started again")
	}
	r.loading = now
	if r.endedWhileLoading(now.Add(time.Second)) {
		t.Error("started again a second time at once")
	}
	r.loading = now.Add(3 * time.Minute)
	if !r.endedWhileLoading(now.Add(3*time.Minute + time.Second)) {
		t.Error("not started again some minutes later")
	}
	r.loading = now.Add(10 * time.Minute)
	if r.endedWhileLoading(now.Add(12 * time.Minute)) {
		t.Error("a load of long ago counts")
	}
}
