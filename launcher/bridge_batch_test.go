package main

import "testing"

// The host's map is found in a packet that holds several messages.
func TestNoteMapInBundle(t *testing.T) {
	b := &gameBridge{host: true}
	b.noteMap([]byte(modProto + "|H|5|6|1|0\nPING|3\nS|Ch1Rictusempra|1|2|3"))
	if got := b.LastMap(); got != "Ch1Rictusempra" {
		t.Fatalf("map %q", got)
	}
	b.noteMap([]byte(modProto + "|H|5|6|1|0\nS|bad map?|1"))
	if got := b.LastMap(); got != "Ch1Rictusempra" {
		t.Fatalf("bad name taken: %q", got)
	}
}
