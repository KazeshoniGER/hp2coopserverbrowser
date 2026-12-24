package main

import (
	"context"
	"net"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func testApp(t *testing.T) *App {
	ctx, cancel := context.WithCancel(context.Background())
	cancel() // (nothing is sent)
	nc, err := newNostrClient(ctx, "0000000000000000000000000000000000000000000000000000000000000001")
	if err != nil {
		t.Fatal(err)
	}
	return &App{ctx: ctx, nc: nc, settings: &settingsStore{}, mode: "lobby",
		joinLimit: newLimiter(10.0/60, 10), openLimit: newLimiter(30.0/60, 15), backLimit: newLimiter(20.0/60, 20)}
}

// While the partner of a running game reconnects, nobody else gets the seat.
func TestSeatKeptForPartner(t *testing.T) {
	a := testApp(t)
	r := &room{isHost: true, started: true, lost: true, token: newToken(), peerPK: "partner"}
	a.room = r
	a.handleJoinRequest("stranger", Signal{Type: "join", SDP: "x"})
	if r.peer != nil || r.peerPK != "partner" || !r.lost {
		t.Fatalf("the stranger got in: %+v", r)
	}
	// a flood of joins does not use up what the partner may ask
	for i := 0; i < 50; i++ {
		a.handleJoinRequest("stranger", Signal{Type: "join", SDP: "x"})
	}
	if !a.backLimit.allow() {
		t.Fatal("the partner's requests ran out")
	}
}

// "gameGone" pauses the host's game once for each game of the partner.
func TestGameGoneOnce(t *testing.T) {
	a := testApp(t)
	game, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer game.Close()
	own, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer own.Close()
	br := &gameBridge{udp: own, dst: game.LocalAddr().(*net.UDPAddr)}
	heard := func() bool {
		game.SetReadDeadline(time.Now().Add(200 * time.Millisecond))
		_, err := game.Read(make([]byte, 100))
		return err == nil
	}
	r := &room{isHost: true, started: true, br: br}
	a.room = r
	a.onCtl(r, CtlMsg{Type: "gameGone"})
	if !r.gameGone {
		t.Fatal("not taken")
	}
	if !heard() {
		t.Fatal("not passed on")
	}
	a.onCtl(r, CtlMsg{Type: "gameGone"})
	if heard() {
		t.Fatal("passed on twice")
	}
	r.gameGone, r.started = false, false
	a.onCtl(r, CtlMsg{Type: "gameGone"})
	if r.gameGone {
		t.Fatal("taken without a running game")
	}
}

// The host starts our game only after our Ready, and again only if we asked.
func TestHostCannotRestartGame(t *testing.T) {
	a := testApp(t)
	r := &room{started: true, connected: true, myReady: true}
	a.room = r
	a.onCtl(r, CtlMsg{Type: "rejoinOk"})
	time.Sleep(20 * time.Millisecond)
	if r.rejoin || r.launching {
		t.Fatal("started without being asked")
	}
	a.onCtl(r, CtlMsg{Type: "gameEnded"})
	if r.myReady {
		t.Fatal("still ready after the game")
	}
	a.onCtl(r, CtlMsg{Type: "start", Text: newToken()})
	if r.launching || r.started {
		t.Fatal("started without Ready")
	}
}

// Back again: the partner's next game that ends counts anew.
func TestGameGoneAfterResume(t *testing.T) {
	a := testApp(t)
	r := &room{isHost: true, started: true, lost: true, gameGone: true, br: &gameBridge{}}
	a.room = r
	l := &peerLink{}
	a.onResumed(r, l)
	if r.lost || r.gameGone || !r.connected || r.peer != l {
		t.Fatalf("not back: %+v", r)
	}
	a.onCtl(r, CtlMsg{Type: "gameGone"})
	if !r.gameGone {
		t.Fatal("the second time is not taken")
	}
}

// Who takes the seat but never gets through loses it; a connected partner
// and a later one keep theirs.
func TestSilentSeatIsFreed(t *testing.T) {
	a := testApp(t)
	silent := &peerLink{closed: true}
	r := &room{isHost: true, peer: silent, peerPK: "stranger", offer: "o", answer: "a"}
	a.room = r
	a.freeSeat(r, silent)
	if r.peer != nil || r.peerPK != "" || r.offer != "" {
		t.Fatalf("the seat is still taken: %+v", r)
	}
	for _, r := range []*room{
		{isHost: true, connected: true, peer: silent},
		{isHost: true, started: true, peer: silent},
		{isHost: true, peer: &peerLink{closed: true}},
	} {
		a.room = r
		a.freeSeat(r, silent)
		if r.peer == nil {
			t.Fatalf("the partner lost the seat: %+v", r)
		}
	}
}

// Words over a dropped link count no more, and nobody changes their name
// in the middle of a chat.
func TestOnlyThePartnersWords(t *testing.T) {
	a := testApp(t)
	now, old := &peerLink{closed: true}, &peerLink{closed: true}
	r := &room{isHost: true, connected: true, peer: now}
	a.room = r
	a.setupLinkHandlers(r, now)
	a.setupLinkHandlers(r, old)
	now.onCtl(CtlMsg{Type: "hello", Name: "Ron"})
	now.onCtl(CtlMsg{Type: "hello", Name: "Harry"})
	old.onCtl(CtlMsg{Type: "leave"})
	if r.peerName != "Ron" || r.peer != now {
		t.Fatalf("name %q, still there: %v", r.peerName, r.peer == now)
	}
	var gone *peerLink
	gone.SendCtl(CtlMsg{Type: "start"}) // (left while our game started)
}

// A host that answers a request to come back with the wrong word does not
// bring our launcher down.
func TestWrongAnswerWhileComingBack(t *testing.T) {
	a := testApp(t)
	a.mode = "joining"
	r := &room{started: true, lost: true, rejoin: true, hostPK: "host", pending: &peerLink{closed: true}}
	a.room = r
	a.onSignal("host", Signal{Version: protoVersion, Type: "answer", SDP: "x"})
	if r.answered || a.room != r {
		t.Fatal("taken as an answer")
	}
}

// While our game runs nobody new takes the seat, also after the partner has
// left for good, and it is not started a second time.
func TestNothingNewDuringAGame(t *testing.T) {
	a := testApp(t)
	r := &room{isHost: true, started: true, inGame: true, myReady: true, peerReady: true, info: LobbyInfo{Players: 2}}
	a.room = r
	a.handleJoinRequest("stranger", Signal{Type: "join", SDP: "x"})
	if r.peer != nil || r.peerPK != "" {
		t.Fatal("the stranger got in")
	}
	r.connected, r.token = true, "mine"
	if a.Start() == nil || r.token != "mine" || !r.started {
		t.Fatal("started again over the running game")
	}
}

// What a dropped link brings about late does not touch who came since.
func TestLateGoodbye(t *testing.T) {
	a := testApp(t)
	old, now := &peerLink{closed: true}, &peerLink{closed: true}
	r := &room{isHost: true, connected: true, peer: now, peerPK: "new"}
	a.room = r
	a.peerGone(r, old)
	if r.peer != now || !r.connected {
		t.Fatal("the new partner was thrown out")
	}
	a.failJoin(&room{}, M("err.connectionLost"))
	if a.room != r {
		t.Fatal("the end of another room ended ours")
	}
}

// "Rejoin" from the main menu goes back into the running game: from the last
// shared save, not into a new game. Nothing else starts ours meanwhile.
func TestRejoinStaysARejoin(t *testing.T) {
	a := testApp(t)
	l := &peerLink{}
	// (no token: nothing is written to the disk; no game folder: nothing starts)
	r := &room{hostPK: "host", peerPK: "host", started: true, lost: true, rejoin: true, myReady: true, pending: l}
	a.room, a.mode = r, "joining"
	a.onResumed(r, l)
	a.mu.Lock()
	defer a.mu.Unlock()
	if !r.rejoin {
		t.Fatal("the game would start anew")
	}
}

// An answer to an earlier offer does not fit the connection we build now.
func TestAnswerToAnOldOffer(t *testing.T) {
	a := testApp(t)
	l := &peerLink{}
	r := &room{hostPK: "host", started: true, lost: true, pending: l, pendingOffer: "second"}
	a.room, a.mode = r, "joining"
	a.onResumeAnswer("host", Signal{Type: "resume-ok", SDP: "x", Re: offerTag("first")})
	if r.answered {
		t.Fatal("the late answer was taken")
	}
	r = &room{hostPK: "host", peer: l, pendingOffer: "second"}
	a.room = r
	a.onSignal("host", Signal{Type: "answer", SDP: "x", Re: offerTag("first")})
	if r.answered || a.room != r {
		t.Fatal("the late answer to a join was taken")
	}
}

// A copy that is finished takes the place of the old one, all of it.
func TestMoveSave(t *testing.T) {
	dir := t.TempDir()
	put := func(name, s string) {
		p := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(s), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	old, fresh := filepath.Join(dir, "a"), filepath.Join(dir, "a-new")
	put("a.usa", "old")
	put("a.mus", "old")
	put("a-maps/x_pa.usa", "old")
	put("a-new.usa", "new")
	put("a-new-maps/y_pa.usa", "new")
	if err := moveSave(fresh, old); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(old + ".usa"); string(b) != "new" {
		t.Fatal("the old save is still there")
	}
	for _, gone := range []string{"a.mus", "a-maps/x_pa.usa", "a-new.usa", "a-new-maps"} {
		if _, err := os.Stat(filepath.Join(dir, gone)); err == nil {
			t.Fatal("left over: " + gone)
		}
	}
	if _, err := os.Stat(filepath.Join(dir, "a-maps/y_pa.usa")); err != nil {
		t.Fatal("the map states did not come along")
	}
}

// After a game the guest presses Ready again, also when its own game is still
// open: else the host could start the next one without it.
func TestReadyAgainAfterAGame(t *testing.T) {
	a := testApp(t)
	r := &room{hostPK: "host", started: true, inGame: true, myReady: true, connected: true}
	a.room = r
	a.onCtl(r, CtlMsg{Type: "gameEnded"})
	if r.myReady || r.started {
		t.Fatal("still ready for a game we would miss")
	}
}

// The guest knows the session before the host's game runs, and offers no
// "Start the game again" yet.
func TestSessionBeforeStart(t *testing.T) {
	a := testApp(t)
	r := &room{hostPK: "host", myReady: true}
	a.room = r
	a.onCtl(r, CtlMsg{Type: "session", Text: "rubbish"})
	if r.started {
		t.Fatal("no real token")
	}
	tok := newToken()
	a.onCtl(r, CtlMsg{Type: "session", Text: tok})
	if !r.started || r.token != tok || !r.startDue {
		t.Fatal("the session is not known")
	}
}

// The words a returning guest needs: the start point and the reviving rule.
func TestSettingsWords(t *testing.T) {
	w := (&room{isHost: true, start: "ch:5", noRevive: true}).settingsWords()
	if len(w) != 2 || w[0].Text != "0" || w[1].Type != "startpoint" || w[1].Text != "ch:5" {
		t.Fatalf("%+v", w)
	}
	if (&room{}).settingsWords() != nil {
		t.Fatal("the guest sets nothing")
	}
}
