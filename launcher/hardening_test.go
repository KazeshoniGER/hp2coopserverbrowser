package main

import (
	"strings"
	"testing"
	"time"

	"github.com/nbd-wtf/go-nostr"
	"github.com/pion/webrtc/v4"
)

// linkPair connects two links on this PC.
func linkPair(t *testing.T) (host, joiner *peerLink) {
	t.Helper()
	joiner, offer, err := newJoinerLink(nil)
	if err != nil {
		t.Fatal(err)
	}
	host, answer, err := newHostLink(nil, offer, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { host.Close(); joiner.Close() })
	if err := joiner.AcceptAnswer(answer); err != nil {
		t.Fatal(err)
	}
	if !within(15*time.Second, func() bool { _, g := host.channels(); return host.ctlOpen() && joiner.ctlOpen() && g != nil }) {
		t.Fatal("the links did not connect")
	}
	return host, joiner
}

func within(d time.Duration, ok func() bool) bool {
	for end := time.Now().Add(d); time.Now().Before(end); time.Sleep(20 * time.Millisecond) {
		if ok() {
			return true
		}
	}
	return ok()
}

func (l *peerLink) isClosed() bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.closed
}

// Only one "game" and one "ctl" channel, opened by the joiner.
func TestStrangeChannelsEndTheLink(t *testing.T) {
	for _, label := range []string{"game", "ctl", "other"} {
		host, joiner := linkPair(t)
		if _, err := joiner.pc.CreateDataChannel(label, nil); err != nil {
			t.Fatal(err)
		}
		if !within(5*time.Second, host.isClosed) {
			t.Errorf("host: a further channel %q was let in", label)
		}
	}
	host, joiner := linkPair(t)
	if _, err := host.pc.CreateDataChannel("ctl", nil); err != nil {
		t.Fatal(err)
	}
	if !within(5*time.Second, joiner.isClosed) {
		t.Error("joiner: the host's own channel was let in")
	}
}

// Messages still pass, both ways, with the small limits.
func TestLinkCarriesMessages(t *testing.T) {
	host, joiner := linkPair(t)
	got := make(chan string, 2)
	host.onCtl = func(m CtlMsg) { got <- "host " + m.Text }
	joiner.onCtl = func(m CtlMsg) { got <- "joiner " + m.Text }
	joiner.SendCtl(CtlMsg{Type: "chat", Text: "a"})
	host.SendCtl(CtlMsg{Type: "chat", Text: "b"})
	for i := 0; i < 2; i++ {
		select {
		case <-got:
		case <-time.After(5 * time.Second):
			t.Fatal("a message did not arrive")
		}
	}
	if joiner.pc.ConnectionState() != webrtc.PeerConnectionStateConnected {
		t.Fatal("the link broke")
	}
}

func TestTimely(t *testing.T) {
	for d, want := range map[time.Duration]bool{0: true, -4 * time.Minute: true, 4 * time.Minute: true,
		-6 * time.Minute: false, 6 * time.Minute: false, 1000 * time.Hour: false} {
		if got := timely(nostr.Timestamp(time.Now().Add(d).Unix())); got != want {
			t.Errorf("%v from now: %v, want %v", d, got, want)
		}
	}
	if timely(nostr.Timestamp(1<<62)) || timely(nostr.Timestamp(-1<<62)) {
		t.Error("a time out of range counts as now")
	}
}

// Nothing that is not seen, or turns the text around it.
func TestHiddenRunes(t *testing.T) {
	in := "a\u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069\u200b\u200e\u200f\ufeff\u2028\u2029\x00\x7f\u0085b"
	if got := cleanName(in, 40); got != "ab" {
		t.Errorf("cleanName = %q", got)
	}
	if got := cleanChat(in); got != "ab" {
		t.Errorf("cleanChat = %q", got)
	}
	if got := cleanName("Zoë 哈利 Łukasz", 40); got != "Zoë 哈利 Łukasz" {
		t.Errorf("a plain name changed: %q", got)
	}
}

// The partner's chat is limited here too, whatever their launcher does.
func TestChatFlood(t *testing.T) {
	a := testApp(t)
	a.chatIn = newLimiter(2, 10)
	r := &room{isHost: true, peerName: "x"}
	a.room = r
	for i := 0; i < 500; i++ {
		a.onCtl(r, CtlMsg{Type: "chat", Text: "hi"})
	}
	if n := len(r.chat); n < 10 || n > 12 {
		t.Fatalf("%d lines of a flood were shown", n)
	}
}

// While one answer is being made, further joins neither start another one
// nor use up the attempts.
func TestOneAnswerAtATime(t *testing.T) {
	a := testApp(t)
	r := &room{isHost: true, answering: true}
	a.room = r
	for i := 0; i < 50; i++ {
		a.handleJoinRequest("k", Signal{Type: "join", SDP: "x"})
	}
	if !a.openLimit.allow() || a.openLimit.tokens < 13 || !a.peerLimit("k") {
		t.Fatal("waiting requests used up the attempts")
	}
}

// An answer to an old question changes nothing.
func TestProbeAnswerMustFit(t *testing.T) {
	a := testApp(t)
	dir := t.TempDir()
	t.Setenv("APPDATA", dir)
	t.Setenv("XDG_CONFIG_HOME", dir)
	t.Setenv("HOME", dir)
	host := strings.Repeat("a", 64)
	rec := rejoinRecord{HostPK: host, Token: newToken(), HostName: "Host", At: time.Now().Unix()}
	saveRejoin(rec)
	if _, ok := loadRejoin(); !ok {
		t.Fatal("the session was not kept")
	}
	a.probeNo = "now"
	a.onProbeState(host, Signal{Type: "probe-state", Reason: "wait", Re: "before"})
	if !a.rejoinSeen.IsZero() {
		t.Fatal("an old answer was taken")
	}
	a.onProbeState(host, Signal{Type: "probe-state", Reason: "wait", Re: "now"})
	if a.rejoinSeen.IsZero() {
		t.Fatal("the right answer was not taken")
	}
}
