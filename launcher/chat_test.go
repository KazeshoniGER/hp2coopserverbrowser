package main

import "testing"

func TestCleanChat(t *testing.T) {
	cases := map[string]string{
		"  hi  ":         "hi",
		"a\x00b\nc\x1bd": "abcd",
		"evil‮txt.exe":   "eviltxt.exe",
		"<b>x</b>":       "<b>x</b>", // shown as text, never as HTML
	}
	for in, want := range cases {
		if got := cleanChat(in); got != want {
			t.Errorf("cleanChat(%q) = %q, want %q", in, got, want)
		}
	}
	long := ""
	for i := 0; i < 500; i++ {
		long += "ä"
	}
	if n := len([]rune(cleanChat(long))); n != maxChatText {
		t.Errorf("length %d, want %d", n, maxChatText)
	}
	r := &room{}
	for i := 0; i < maxChatLines+10; i++ {
		r.addChat(ChatLine{Text: "x"})
	}
	if len(r.chat) != maxChatLines {
		t.Errorf("chat history %d, want %d", len(r.chat), maxChatLines)
	}
}

func TestCleanNameProtocolChars(t *testing.T) {
	if got := cleanName("a|b\u202e[c]=\"d\\e\nf", 20); got != "abcdef" {
		t.Errorf("cleanName = %q", got)
	}
}
