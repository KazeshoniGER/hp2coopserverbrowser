package main

import (
	"os"
	"testing"
)

// Set HP2_ICON_OUT to a folder to write the menu icons there for a look.
func TestCoopIconsPreview(t *testing.T) {
	out := os.Getenv("HP2_ICON_OUT")
	if out == "" {
		t.Skip("HP2_ICON_OUT not set")
	}
	if err := writeCoopIcons(out); err != nil {
		t.Fatal(err)
	}
}
