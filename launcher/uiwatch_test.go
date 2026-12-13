package main

import (
	"testing"
	"time"
)

func TestUIWatchGone(t *testing.T) {
	var u uiWatch
	now := time.Now()
	if u.gone(now.Add(time.Hour)) {
		t.Fatal("never seen: must not quit")
	}
	u.Ping()
	if u.gone(time.Now().Add(time.Minute)) {
		t.Fatal("minimised window (slow polls) must not quit after 1 min")
	}
	if !u.gone(time.Now().Add(uiSilentQuit + time.Second)) {
		t.Fatal("silent for longer than uiSilentQuit: should quit")
	}
	u.Bye()
	if u.gone(time.Now().Add(2 * time.Second)) {
		t.Fatal("goodbye: wait for the grace period (reload)")
	}
	if !u.gone(time.Now().Add(uiByeGrace + time.Second)) {
		t.Fatal("goodbye and no poll after it: should quit")
	}
	time.Sleep(2 * time.Millisecond)
	u.Ping() // page reloaded
	if u.gone(time.Now().Add(uiByeGrace + time.Second)) {
		t.Fatal("polled again after goodbye (reload): must not quit")
	}
}
