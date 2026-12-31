package main

import (
	"context"
	"crypto/subtle"
	"log"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

type Player struct {
	Name      string `json:"name"`
	Character string `json:"character"`
	IsHost    bool   `json:"isHost"`
	IsYou     bool   `json:"isYou"`
	Ready     bool   `json:"ready"`
}

type room struct {
	info     LobbyInfo
	isHost   bool
	password string
	hostPK   string // for joiners: whom we joined

	peer   *peerLink
	peerPK string
	// handshake: the host's answer is sent again when the request comes
	// again (a signal lost on the relays); the joiner takes only the first.
	offer      string
	answer     string
	answering  bool // host: an answer is being prepared just now
	answered   bool
	answeredAt time.Time // joiner, coming back: then
	repeats    int       // host: how often our answer was sent again
	named      bool      // the partner has said their name
	peerName   string
	peerChar   string
	peerVoice  int
	connected  bool
	inGame     bool

	// Per-lobby choice: starts with the profile character, can be changed
	// for this round without touching the profile. Locked while ready.
	myChar    string
	myVoice   int
	myReady   bool
	peerReady bool

	chat   []ChatLine
	banned map[string]bool // host: players kicked from this lobby
	start  string          // start point chosen by the host (see startpoint.go)
	// noRevive: the host switched reviving off (zero value = allowed).
	noRevive bool

	// A started game (see rejoin.go). The bridge to the local game outlives
	// a link, so a new link can take over while the games run on.
	br           *gameBridge
	started      bool      // the host started the game in this session
	token        string    // rejoin secret of this session
	startedAt    time.Time // when the host started the game (saves from before are not this game's)
	lost         bool      // the link broke during the game: waiting / reconnecting
	lostAt       time.Time // ... since then
	tries        int       // joiner: which reconnect is at work (only the newest goes on)
	alone        bool      // host: plays on alone, no rejoin
	launching    bool      // our game is being started
	startDue     bool      // joiner: the host's game is being started, ours comes next
	endedToken   string    // host: the token of the session that ended (a late partner gets a no)
	gameGone     bool      // host: the partner's launcher said their game is gone
	loading      time.Time // joiner: our game loads a save since; zero: it does not
	broughtBack  time.Time // ... it ended there, and we started it again
	askedBack    bool      // joiner: we asked to come back into the running game
	hostAlone    bool      // joiner: the host plays on alone, our games stay apart
	pending      *peerLink // a new link being built after a loss
	pendingOffer string
	rejoin       bool   // joiner: back via "Rejoin"; the game starts when connected
	rejoinMap    string // joiner: the host's map to start on
}

// ChatLine is one lobby chat message. Text is plain text: the UI only ever
// shows it with textContent, never as HTML.
type ChatLine struct {
	From   string `json:"from"`
	Text   string `json:"text"`
	Mine   bool   `json:"mine"`
	System string `json:"system,omitempty"` // i18n key for join/leave/kick notes
	At     int64  `json:"at"`
}

const (
	maxChatText  = 200
	maxChatLines = 60
)

func (r *room) addChat(c ChatLine) {
	c.At = time.Now().Unix()
	r.chat = append(r.chat, c)
	if len(r.chat) > maxChatLines {
		r.chat = append([]ChatLine(nil), r.chat[len(r.chat)-maxChatLines:]...)
	}
}

// cleanChat strips control characters and limits the length.
func cleanChat(s string) string {
	var b strings.Builder
	for _, c := range strings.TrimSpace(s) {
		if hiddenRune(c) {
			continue
		}
		b.WriteRune(c)
	}
	out := []rune(b.String())
	if len(out) > maxChatText {
		out = out[:maxChatText]
	}
	return string(out)
}

type App struct {
	mu       sync.Mutex
	ctx      context.Context
	settings *settingsStore
	nc       *nostrClient
	game     gameRunner
	keeping  atomic.Int32 // shared saves being copied just now

	mode       string // idle | joining | lobby
	room       *room
	lobbies    []LobbyInfo
	refreshing bool
	lastScan   time.Time
	status     *Msg
	errMsg     *Msg
	stopHost   context.CancelFunc
	joinTimer  *time.Timer
	joinNo     int // which attempt to join is the newest

	rejoinSeen time.Time // the host of our saved session still waits (probe answer)
	rejoinName string
	rejoinID   string // its public key: its lobby in the list

	joinLimit rateLimiter             // all join requests to a lobby with a password (slows down guessing)
	openLimit rateLimiter             // all join requests to an open lobby
	backLimit rateLimiter             // the partner of a running game (they know its token)
	chatLimit rateLimiter             // our own chat messages
	chatIn    rateLimiter             // the partner's
	probeNo   string                  // which question to the host the next answer must name
	perPeer   map[string]*rateLimiter // per requesting key
}

// peerLimit allows each key 3 attempts per minute. Caller holds a.mu.
func (a *App) peerLimit(pk string) bool {
	if a.perPeer == nil || len(a.perPeer) > 1000 {
		a.perPeer = map[string]*rateLimiter{}
	}
	l := a.perPeer[pk]
	if l == nil {
		nl := newLimiter(3.0/60, 3)
		l = &nl
		a.perPeer[pk] = l
	}
	return l.allow()
}

func newApp(ctx context.Context, st *settingsStore) (*App, error) {
	nc, err := newNostrClient(ctx, st.Get().SecretKey)
	if err != nil {
		return nil, err
	}
	a := &App{ctx: ctx, settings: st, nc: nc, mode: "idle", joinLimit: newLimiter(10.0/60, 10), openLimit: newLimiter(30.0/60, 15), backLimit: newLimiter(20.0/60, 20), chatLimit: newLimiter(2, 5), chatIn: newLimiter(2, 10)}
	go nc.ListenSignals(ctx, a.onSignal)
	go a.probeLoop()
	return a, nil
}

func (a *App) setErr(m *Msg) {
	a.errMsg = m
	log.Println("error:", UIError{m}.Error())
}

// ---------- browsing ----------

func (a *App) Refresh() {
	a.mu.Lock()
	if a.refreshing {
		a.mu.Unlock()
		return
	}
	a.refreshing = true
	a.mu.Unlock()
	go func() {
		list := a.nc.FetchLobbies(4 * time.Second)
		sort.Slice(list, func(i, j int) bool { return list[i].Seen > list[j].Seen })
		a.mu.Lock()
		own := a.nc.pk
		filtered := list[:0]
		for _, l := range list {
			if l.ID != own {
				filtered = append(filtered, l)
			}
		}
		a.lobbies = filtered
		a.lastScan = time.Now()
		a.refreshing = false
		a.mu.Unlock()
	}()
}

// ---------- hosting ----------

func (a *App) Host(name, password string) error {
	s := a.settings.Get()
	if s.PlayerName == "" {
		return E("err.noName")
	}
	if err := gameNotReady(s.GamePath); err != nil {
		return err
	}
	name = cleanName(name, 32)
	if name == "" {
		name = s.PlayerName + "'s lobby"
	}
	a.mu.Lock()
	if a.mode != "idle" {
		a.mu.Unlock()
		return E("err.alreadyInLobby")
	}
	r := &room{
		isHost:   true,
		password: password,
		myChar:   s.Character,
		myVoice:  s.Voice,
		info: LobbyInfo{
			Name: name, HostName: s.PlayerName, Locked: password != "",
			Players: 1, Max: 2, Version: protoVersion, App: version,
			Game: detectExtended(s.GamePath).Tag,
		},
	}
	a.room = r
	a.mode = "lobby"
	a.errMsg = nil
	a.status = M("status.publishing")
	ctx, cancel := context.WithCancel(a.ctx)
	a.stopHost = cancel
	a.mu.Unlock()

	go a.announceLoop(ctx)
	return nil
}

func (a *App) announceLoop(ctx context.Context) {
	t := time.NewTicker(lobbyInterval)
	defer t.Stop()
	for {
		a.mu.Lock()
		if a.room == nil || !a.room.isHost {
			a.mu.Unlock()
			return
		}
		info := a.room.info
		a.mu.Unlock()
		err := a.nc.PublishLobby(info)
		a.mu.Lock()
		if err != nil {
			a.status = M("status.publishFailed", "detail", err.Error())
		} else if a.room != nil && !a.room.connected {
			a.status = M("status.waitingForPlayer")
		}
		a.mu.Unlock()
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}

func (a *App) republish() {
	a.mu.Lock()
	if a.room == nil || !a.room.isHost {
		a.mu.Unlock()
		return
	}
	info := a.room.info
	a.mu.Unlock()
	go func() { _ = a.nc.PublishLobby(info) }()
}

// ---------- joining ----------

func (a *App) Join(hostPK, password string) error {
	s := a.settings.Get()
	if s.PlayerName == "" {
		return E("err.noName")
	}
	if err := gameNotReady(s.GamePath); err != nil {
		return err
	}
	mine := detectExtended(s.GamePath).Tag
	a.mu.Lock()
	if a.mode != "idle" {
		a.mu.Unlock()
		return E("err.alreadyInLobby")
	}
	var info LobbyInfo
	for _, l := range a.lobbies {
		if l.ID == hostPK {
			info = l
		}
	}
	if info.ID == "" {
		a.mu.Unlock()
		return E("err.lobbyGone")
	}
	// Both need the same launcher (the mod's packets change between versions).
	if info.App != "" && info.App != version {
		a.mu.Unlock()
		if newerVersion(info.App, version) {
			return E("err.hostNewer", "version", info.App, "mine", version)
		}
		return E("err.hostOlder", "version", info.App, "mine", version)
	}
	// ... and the same Extended Mod with the same add-ons (the same maps).
	if info.Game != mine {
		a.mu.Unlock()
		host := gameTagText(info.Game)
		if info.Game == "" {
			host = "?"
		}
		return E("err.gameDiffers", "host", host, "mine", gameTagText(mine))
	}
	a.mode = "joining"
	a.joinNo++
	no := a.joinNo
	a.errMsg = nil
	a.status = M("status.preparing")
	a.mu.Unlock()

	go func() {
		link, offer, err := newJoinerLink(s.ExtraICE)
		if err != nil {
			a.mu.Lock()
			ours := a.joinNo == no
			a.mu.Unlock()
			if ours {
				a.failJoin(nil, M("err.prepareFailed", "detail", err.Error()))
			}
			return
		}
		r := &room{info: info, hostPK: hostPK, peer: link, peerPK: hostPK, peerName: info.HostName, myChar: s.Character, myVoice: s.Voice, pendingOffer: offer}
		a.setupLinkHandlers(r, link)
		a.mu.Lock()
		if a.mode != "joining" || a.joinNo != no { // cancelled meanwhile (and another one begun)
			a.mu.Unlock()
			link.Close()
			return
		}
		a.room = r
		a.status = M("status.requestSent")
		a.joinTimer = time.AfterFunc(30*time.Second, func() {
			a.mu.Lock()
			stuck := a.mode == "joining" && a.room == r
			a.mu.Unlock()
			if stuck {
				a.failJoin(r, M("err.hostTimeout"))
			}
		})
		a.mu.Unlock()
		req := Signal{
			Type: "join", Name: s.PlayerName, Character: s.Character, Voice: s.Voice,
			Password: password, SDP: offer,
		}
		if err := a.nc.SendSignal(hostPK, req); err != nil {
			a.failJoin(r, M("err.sendFailed", "detail", err.Error()))
			return
		}
		// A request can get lost on the relays: ask again until the host
		// answers (it answers repeats with the same answer).
		for i := 0; i < joinResends; i++ {
			select {
			case <-a.ctx.Done():
				return
			case <-time.After(joinResendEvery):
			}
			a.mu.Lock()
			waiting := a.mode == "joining" && a.room == r && !r.answered
			a.mu.Unlock()
			if !waiting {
				return
			}
			log.Printf("join: no answer yet, asking again (%d)", i+1)
			_ = a.nc.SendSignal(hostPK, req)
		}
	}()
	return nil
}

const (
	joinResendEvery = 4 * time.Second
	joinResends     = 5
	seatTimeout     = 45 * time.Second // host: longer than any joiner waits
)

// failJoin ends r, if we are still in it.
func (a *App) failJoin(r *room, msg *Msg) {
	a.mu.Lock()
	if a.room != r {
		a.mu.Unlock()
		return
	}
	a.room = nil
	a.mode = "idle"
	a.status = nil
	a.setErr(msg)
	if a.joinTimer != nil {
		a.joinTimer.Stop()
	}
	a.mu.Unlock()
	a.closeRoom(r)
}

// closeRoom ends the links and the bridge of a room that is no longer ours.
func (a *App) closeRoom(r *room) {
	if r == nil {
		return
	}
	a.mu.Lock()
	links, br := []*peerLink{r.peer, r.pending}, r.br
	a.mu.Unlock()
	for _, l := range links {
		if l != nil {
			l.Close()
		}
	}
	if br != nil {
		br.Tell("GONE") // the game stops waiting for the partner
		br.Close()
	}
}

// ---------- handshake ----------

func (a *App) onSignal(from string, sig Signal) {
	if sig.Version != protoVersion {
		return
	}
	switch sig.Type {
	case "join":
		a.handleJoinRequest(from, sig)
	case "resume":
		a.handleResume(from, sig)
	case "resume-ok", "resume-no":
		a.onResumeAnswer(from, sig)
	case "probe":
		a.handleProbe(from, sig)
	case "probe-state":
		a.onProbeState(from, sig)
	case "resume-bye":
		a.handleResumeBye(from, sig)
	case "answer", "reject":
		a.mu.Lock()
		r := a.room
		// (coming back into a game has its own answers: no peer yet then)
		ok := a.mode == "joining" && r != nil && r.hostPK == from && !r.answered && r.peer != nil &&
			(sig.Re == offerTag(r.pendingOffer) || (sig.Type == "reject" && sig.Re == "")) // (an older host's no)
		var peer *peerLink
		if ok {
			peer = r.peer
			r.answered = true // a repeated answer is ignored
		}
		a.mu.Unlock()
		if !ok {
			return
		}
		if sig.Type == "reject" {
			reason := sig.Reason
			if !rejectReasons[reason] {
				reason = "hostError"
			}
			a.failJoin(r, M("err.rejected."+reason))
			return
		}
		if err := peer.AcceptAnswer(sig.SDP); err != nil {
			a.failJoin(r, M("err.badAnswer", "detail", err.Error()))
			return
		}
		a.mu.Lock()
		a.status = M("status.connecting")
		a.mu.Unlock()
	}
}

func (a *App) handleJoinRequest(from string, sig Signal) {
	if len(sig.SDP) == 0 || len(sig.SDP) > 32*1024 {
		return
	}
	a.mu.Lock()
	r := a.room
	if a.mode != "lobby" || r == nil || !r.isHost {
		a.mu.Unlock()
		return
	}
	if r.peer != nil && r.peerPK == from && !r.connected && sig.SDP == r.offer && r.repeats < joinResends {
		// the same request again: our answer got lost on the relays
		r.repeats++
		answer := r.answer
		a.mu.Unlock()
		log.Println("join request repeated: answer sent again")
		go a.nc.SendSignal(from, Signal{Type: "answer", SDP: answer, Re: offerTag(sig.SDP)})
		return
	}
	if r.answering { // one at a time; the others ask again in a moment
		a.mu.Unlock()
		return
	}
	// Limit join attempts (also slows down password guessing): a few per
	// player and a cap for everyone together. The player's own comes first:
	// one key alone cannot use up everyone's.
	if !a.peerLimit(from) {
		a.mu.Unlock()
		return
	}
	reject := ""
	if r.banned[from] {
		// Answer kicked players right away (they would otherwise wait for
		// the timeout).
		a.mu.Unlock()
		log.Println("join request from a kicked player: rejected")
		go a.nc.SendSignal(from, Signal{Type: "reject", Reason: "kicked", Re: offerTag(sig.SDP)})
		return
	}
	if r.peer != nil && r.peerPK == from && !r.connected {
		if sig.SDP == r.offer { // answered often enough
			a.mu.Unlock()
			return
		}
		// a new attempt of the same player (the last one timed out on
		// their side): drop the half-made connection and start over
		log.Println("join request: new attempt, old handshake dropped")
		old := r.peer
		r.peer, r.peerPK, r.offer, r.answer = nil, "", "", ""
		go old.Close()
	}
	if r.peer != nil && r.peerPK == from { // already connected: a late repeat
		a.mu.Unlock()
		return
	}
	limit := &a.openLimit
	if r.password != "" {
		limit = &a.joinLimit
	}
	if !limit.allow() {
		a.mu.Unlock()
		log.Println("join request dropped: too many requests")
		return
	}
	switch {
	case r.peer != nil && r.peerPK != from, r.started:
		// (a running game keeps the seat for its partner: they come back
		// with its token, see handleResume)
		reject = "full"
	case r.password != "" && subtle.ConstantTimeCompare([]byte(r.password), []byte(sig.Password)) != 1:
		reject = "badPassword"
	}
	r.answering = reject == ""
	a.mu.Unlock()
	if reject != "" {
		go a.nc.SendSignal(from, Signal{Type: "reject", Reason: reject, Re: offerTag(sig.SDP)})
		return
	}

	// (it takes seconds, and the partner of a game may ask meanwhile)
	go a.answerJoin(r, from, sig)
}

// answerJoin gives the free seat to who asked for it.
func (a *App) answerJoin(r *room, from string, sig Signal) {
	defer func() {
		a.mu.Lock()
		r.answering = false
		a.mu.Unlock()
	}()
	extra := a.settings.Get().ExtraICE
	link, answer, err := newHostLink(extra, sig.SDP, func(l *peerLink) { a.setupLinkHandlers(r, l) })
	if err != nil {
		_ = a.nc.SendSignal(from, Signal{Type: "reject", Reason: "hostError", Re: offerTag(sig.SDP)})
		return
	}
	a.mu.Lock()
	if a.room != r || r.peer != nil || r.started || r.banned[from] {
		a.mu.Unlock()
		link.Close()
		return
	}
	r.peer = link
	r.peerPK = from
	r.offer, r.answer, r.repeats, r.named = sig.SDP, answer, 0, false
	r.peerName = cleanName(sig.Name, 20)
	r.peerChar, r.peerVoice = "harry", 0
	r.setPeerChar(sig.Character, sig.Voice)
	a.status = M("status.peerConnecting", "name", r.peerName)
	a.mu.Unlock()
	// who takes the seat and never gets through does not keep it (the host
	// sees no player yet and could not kick anyone)
	time.AfterFunc(seatTimeout, func() { a.freeSeat(r, link) })
	_ = a.nc.SendSignal(from, Signal{Type: "answer", SDP: answer, Re: offerTag(sig.SDP)})
}

func (a *App) freeSeat(r *room, l *peerLink) {
	a.mu.Lock()
	idle := a.room == r && r.peer == l && !r.connected && !r.started
	a.mu.Unlock()
	if idle {
		log.Println("join: no connection came about, the seat is free again")
		a.peerGone(r, l)
	}
}

func (a *App) setupLinkHandlers(r *room, l *peerLink) {
	l.onState = func(connected bool) {
		if connected {
			a.onConnected(r, l)
		} else {
			a.onDisconnected(r, l)
		}
	}
	l.onCtl = func(m CtlMsg) {
		a.mu.Lock()
		ours := r.peer == l || r.pending == l
		a.mu.Unlock()
		if ours { // (not a late word over a link we have dropped)
			a.onCtl(r, m)
		}
	}
}

func (a *App) onConnected(r *room, l *peerLink) {
	a.mu.Lock()
	if a.room == r && r.lost && l == r.pending {
		if !l.hasCtl() { // the control channel may open a moment later
			a.mu.Unlock()
			return
		}
		a.mu.Unlock()
		a.onResumed(r, l)
		return
	}
	if a.room != r || r.connected || r.peer != l {
		a.mu.Unlock()
		return
	}
	// The control channel may open a moment after the connection itself.
	if !l.hasCtl() {
		a.mu.Unlock()
		return
	}
	r.connected = true
	if a.joinTimer != nil {
		a.joinTimer.Stop()
	}
	a.mode = "lobby"
	if r.isHost {
		r.info.Players = 2
		a.status = M("status.peerJoined", "name", r.peerName)
		r.addChat(ChatLine{From: r.peerName, System: "chat.joined"})
	} else {
		a.status = M("status.waitingForHost")
	}
	peer := r.peer
	hello := CtlMsg{Type: "hello", Character: r.myChar, Voice: r.myVoice, Ready: r.myReady}
	words := r.settingsWords()
	a.mu.Unlock()
	hello.Name = a.settings.Get().PlayerName
	go sendFirst(peer, append([]CtlMsg{hello}, words...))
	a.republish()
}

// settingsWords (host): what the guest must know of the lobby's settings.
func (r *room) settingsWords() []CtlMsg {
	if !r.isHost {
		return nil
	}
	words := []CtlMsg{{Type: "revive", Text: reviveText(!r.noRevive)}}
	if r.start != "" {
		words = append(words, CtlMsg{Type: "startpoint", Text: r.start})
	}
	return words
}

// sendFirst sends the first words over a new link, once its control channel
// is open.
func sendFirst(peer *peerLink, words []CtlMsg) {
	for i := 0; i < 50 && !peer.ctlOpen(); i++ {
		time.Sleep(100 * time.Millisecond)
	}
	for _, m := range words {
		peer.SendCtl(m)
	}
}

func (a *App) onDisconnected(r *room, l *peerLink) {
	a.mu.Lock()
	if a.room != r || r.peer != l {
		a.mu.Unlock()
		return
	}
	if r.started {
		a.mu.Unlock()
		a.linkTrouble(r, l)
		return
	}
	a.mu.Unlock()
	a.peerGone(r, l)
}

// peerGone: the partner left (or the lobby link broke before a game).
// l: their link; a seat taken anew since then is left alone.
func (a *App) peerGone(r *room, l *peerLink) {
	a.mu.Lock()
	if a.room != r || r.peer != l {
		a.mu.Unlock()
		return
	}
	if r.isHost {
		if r.peer != nil {
			go r.peer.Close()
		}
		name := r.peerName
		if name != "" && r.connected {
			r.addChat(ChatLine{From: name, System: "chat.left"})
		}
		r.peer, r.peerPK, r.peerName, r.peerChar = nil, "", "", ""
		r.offer, r.answer = "", ""
		r.connected = false
		r.token, r.lost = "", false
		if r.br != nil {
			r.br.SetLink(nil)
			r.br.Tell("GONE") // the game stops waiting for the partner
		}
		r.peerReady, r.myReady = false, false
		if !r.started { // (else the seat is free when our game ends)
			r.info.Players = 1
		}
		if name != "" {
			a.status = M("status.peerLeft", "name", name)
		}
		a.mu.Unlock()
		a.republish()
		return
	}
	wasJoining := a.mode == "joining"
	a.mu.Unlock()
	if wasJoining {
		a.failJoin(r, M("err.directFailed"))
	} else {
		a.failJoin(r, M("err.connectionLost"))
	}
}

func (a *App) onCtl(r *room, m CtlMsg) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.room != r {
		return
	}
	switch m.Type {
	case "hello":
		// (once: nobody changes into someone else in the middle of a chat)
		if n := cleanName(m.Name, 20); n != "" && !r.named {
			r.peerName, r.named = n, true
		}
		r.setPeerChar(m.Character, m.Voice)
		r.peerReady = m.Ready
	case "character":
		r.setPeerChar(m.Character, m.Voice)
	case "ready":
		r.peerReady = m.Ready
	case "session": // the host's game is being started; ours follows at "start"
		if !r.isHost && r.myReady && !r.inGame && !r.launching && validToken(m.Text) {
			r.token, r.started, r.hostAlone, r.startedAt = m.Text, true, false, time.Now()
			r.startDue = true
			a.noteSession(r)
		}
	case "start":
		r.startDue = false
		// only follow the host if we pressed Ready ourselves
		if !r.isHost && r.myReady && !r.inGame && !r.launching {
			r.launching = true
			r.hostAlone = false
			if validToken(m.Text) {
				r.token = m.Text
				r.started = true
				r.startedAt = time.Now()
				a.noteSession(r)
			}
			r.rejoin = false
			go a.launchGame(r)
		} else if !r.isHost && !r.myReady && !r.inGame && !r.launching && r.peer != nil && validToken(m.Text) {
			// we took our Ready back while the host's game was starting: it
			// waits as for a game that closed, and we can still go in
			r.token, r.started, r.hostAlone, r.startedAt = m.Text, true, false, time.Now()
			go r.peer.SendCtl(CtlMsg{Type: "gameGone"})
		}
	case "rejoinReq": // the partner's game is gone, they want back in
		if r.isHost && r.started && !r.alone && r.br != nil && r.peer != nil {
			r.gameGone = false
			peer, mp := r.peer, r.br.LastMap()
			go peer.SendCtl(CtlMsg{Type: "rejoinOk", Text: mp})
		} else if r.isHost && r.peer != nil {
			peer := r.peer
			go peer.SendCtl(CtlMsg{Type: "alone"})
		}
	case "rejoinOk":
		// the host's map may be unknown yet (its launcher started anew and
		// no state came since): the saved game brings its own map then
		if !r.isHost && r.started && r.askedBack && !r.inGame && !r.launching && (m.Text == "" || mapNameRe.MatchString(m.Text)) {
			r.rejoinMap = m.Text
			r.rejoin = true
			r.askedBack = false
			r.launching = true
			go a.launchGame(r)
		}
	case "alone": // the host plays on alone: no way back into this game
		if !r.isHost {
			r.started, r.token, r.rejoin = false, "", false
			r.hostAlone = true
			a.status = M("status.hostAlone", "name", r.peerName)
			clearRejoin()
			if r.br != nil {
				// a game of ours still starting must not reach the host's
				r.br.SetLink(nil)
				r.br.Tell("GONE")
			}
		}
	case "gameGone": // the joiner's game closed: pause ours until they are back
		// (once for each game of theirs)
		if r.isHost && r.started && !r.alone && !r.gameGone && r.br != nil {
			r.gameGone = true
			r.br.Tell("AWAY")
		}
	case "gameEnded": // the host's game ended
		if !r.isHost {
			r.started, r.token, r.rejoin = false, "", false
			clearRejoin()
			if r.br != nil {
				r.br.Tell("GONE")
			}
			a.unready(r) // (also while our game still runs: the host cannot start the next one yet)
		}
	case "startpoint":
		if !r.isHost && validStartSyntax(m.Text) {
			if r.start != m.Text {
				if r.myReady && !r.inGame {
					a.status = M("status.startChanged", "name", r.peerName)
				}
				r.myReady = false // the host waits for us to confirm again
			}
			r.start = m.Text
		}
	case "revive":
		if !r.isHost && (m.Text == "1" || m.Text == "0") {
			r.noRevive = m.Text == "0"
		}
	case "chat":
		if txt := cleanChat(m.Text); txt != "" && a.chatIn.allow() {
			r.addChat(ChatLine{From: r.peerName, Text: txt})
		}
	case "kick":
		if !r.isHost {
			go a.failJoin(r, M("err.rejected.kicked"))
		}
	case "leave":
		if !r.isHost {
			r.started = false
			clearRejoin()
		}
		go a.peerGone(r, r.peer)
	}
}

// ---------- lobby actions ----------

// setPeerChar takes the partner's character and voice if they are possible.
func (r *room) setPeerChar(id string, voice int) {
	if validCharacter(id) {
		r.peerChar, r.peerVoice = id, cleanVoice(voice)
	}
}

// SetLobbyCharacter changes the character and voice for this lobby only.
func (a *App) SetLobbyCharacter(id string, voice int) error {
	if !validCharacter(id) {
		return E("err.unknownCharacter")
	}
	a.mu.Lock()
	r := a.room
	if r == nil || a.mode != "lobby" {
		a.mu.Unlock()
		return E("err.notInLobby")
	}
	if r.myReady {
		a.mu.Unlock()
		return E("err.unreadyFirst")
	}
	voice = cleanVoice(voice)
	r.myChar, r.myVoice = id, voice
	peer := r.peer
	a.mu.Unlock()
	if peer != nil {
		peer.SendCtl(CtlMsg{Type: "character", Character: id, Voice: voice})
	}
	return nil
}

// SetReady locks (or unlocks) the lobby character.
func (a *App) SetReady(ready bool) error {
	a.mu.Lock()
	r := a.room
	if r == nil || a.mode != "lobby" {
		a.mu.Unlock()
		return E("err.notInLobby")
	}
	if r.inGame {
		a.mu.Unlock()
		return nil
	}
	if ready {
		if err := modNotReady(a.settings.Get().GamePath); err != nil {
			a.mu.Unlock()
			return err
		}
	}
	if ready && !r.isHost {
		start := r.start
		if start == "" {
			start = "new"
		}
		if _, p := roomStart(a.settings.Get().GamePath, start, r.peerPK); p != nil {
			a.mu.Unlock()
			return UIError{p}
		}
	}
	r.myReady = ready
	peer, id, voice := r.peer, r.myChar, r.myVoice
	player := "P2"
	if r.isHost {
		player = "P1"
	}
	a.mu.Unlock()
	if s := a.settings.Get(); ready {
		go prepareVoice(s.GamePath, player, s.Language, id, voice)
	}
	if peer != nil {
		peer.SendCtl(CtlMsg{Type: "ready", Ready: ready})
	}
	return nil
}

// SetStartPoint is the host's choice where the game starts.
func (a *App) SetStartPoint(id string) error {
	gameRoot := a.settings.Get().GamePath
	valid := false
	for _, o := range lobbyStartOptions(gameRoot) {
		if o.ID == id {
			valid = true
		}
	}
	if !valid {
		return E("err.badStartPoint")
	}
	a.mu.Lock()
	r := a.room
	if r == nil || !r.isHost || a.mode != "lobby" || r.inGame {
		a.mu.Unlock()
		return nil
	}
	if r.start != id {
		// the guest checks the new start point and confirms again
		r.peerReady = false
	}
	r.start = id
	peer := r.peer
	a.mu.Unlock()
	if peer != nil {
		peer.SendCtl(CtlMsg{Type: "startpoint", Text: id})
	}
	return nil
}

// goOnFromSave: the host's game is over (or crashed). The next one starts from
// the last save both made in it, unless the host picks something else.
func (a *App) goOnFromSave(r *room) {
	a.mu.Lock()
	pk, since, before := r.peerPK, r.startedAt.Unix(), r.start
	a.mu.Unlock()
	// one made just before the end is still being copied
	for i := 0; i < 200 && a.keeping.Load() > 0; i++ {
		time.Sleep(50 * time.Millisecond)
	}
	a.mu.Lock()
	over := a.room != r || r.inGame || r.launching || r.start != before
	a.mu.Unlock()
	if over {
		return
	}
	for _, c := range sharedSaves() {
		if c.PartnerPK != pk || c.At < since {
			continue
		}
		if a.SetStartPoint(saveStartID(c)) == nil {
			a.mu.Lock()
			if a.room == r {
				a.status = M("status.goOnSave")
			}
			a.mu.Unlock()
		}
		return
	}
}

func reviveText(allow bool) string {
	if allow {
		return "1"
	}
	return "0"
}

// SetRevive is the host's choice whether an unconscious partner can be
// revived with a spell (otherwise they get up at the next cutscene).
func (a *App) SetRevive(allow bool) error {
	a.mu.Lock()
	r := a.room
	if r == nil || !r.isHost || a.mode != "lobby" || r.inGame {
		a.mu.Unlock()
		return nil
	}
	r.noRevive = !allow
	peer := r.peer
	a.mu.Unlock()
	if peer != nil {
		peer.SendCtl(CtlMsg{Type: "revive", Text: reviveText(allow)})
	}
	return nil
}

// Chat sends a lobby chat message to the other player.
func (a *App) Chat(text string) error {
	txt := cleanChat(text)
	if txt == "" {
		return nil
	}
	a.mu.Lock()
	r := a.room
	if r == nil || a.mode != "lobby" {
		a.mu.Unlock()
		return E("err.notInLobby")
	}
	if !a.chatLimit.allow() {
		a.mu.Unlock()
		return E("err.chatTooFast")
	}
	r.addChat(ChatLine{From: a.settings.Get().PlayerName, Text: txt, Mine: true})
	peer := r.peer
	a.mu.Unlock()
	if peer != nil {
		peer.SendCtl(CtlMsg{Type: "chat", Text: txt})
	}
	return nil
}

// Kick removes the other player from the lobby (host only). They cannot
// join this lobby again until it is closed.
func (a *App) Kick() error {
	a.mu.Lock()
	r := a.room
	if r == nil || !r.isHost || r.peer == nil {
		a.mu.Unlock()
		return nil
	}
	if r.inGame || a.game.Running() {
		a.mu.Unlock()
		return E("err.kickInGame")
	}
	if r.banned == nil {
		r.banned = map[string]bool{}
	}
	r.banned[r.peerPK] = true
	peer, name := r.peer, r.peerName
	r.addChat(ChatLine{From: name, System: "chat.kicked"})
	r.connected = false // no "left" note on top of the kick note
	a.mu.Unlock()
	peer.SendCtl(CtlMsg{Type: "kick"})
	time.Sleep(150 * time.Millisecond)
	a.peerGone(r, peer)
	a.mu.Lock()
	if a.room == r {
		a.status = M("status.kicked", "name", name)
	}
	a.mu.Unlock()
	return nil
}

func (a *App) SetCharacter(id string, voice int) error {
	if !validCharacter(id) {
		return E("err.unknownCharacter")
	}
	// Profile character only; a running lobby has its own choice.
	return a.settings.Update(func(s *Settings) { s.Character, s.Voice = id, cleanVoice(voice) })
}

func (a *App) Start() error {
	a.mu.Lock()
	r := a.room
	if r == nil || !r.isHost {
		a.mu.Unlock()
		return E("err.onlyHostStarts")
	}
	if !r.connected {
		a.mu.Unlock()
		return E("err.noPlayerYet")
	}
	if !r.myReady || !r.peerReady {
		a.mu.Unlock()
		return E("err.notAllReady")
	}
	if r.inGame || r.launching || a.game.Running() {
		a.mu.Unlock()
		return E("err.gameAlreadyRunning")
	}
	r.launching = true
	r.token = newToken()
	r.started, r.startedAt = true, time.Now()
	r.alone, r.lost, r.gameGone = false, false, false
	token, peer := r.token, r.peer
	a.mu.Unlock()
	// (first: should the link break while our game starts, they can come back)
	peer.SendCtl(CtlMsg{Type: "session", Text: token})
	if err := a.launchGame(r); err != nil {
		a.mu.Lock()
		r.started, r.token = false, ""
		peer = r.peer
		a.mu.Unlock()
		peer.SendCtl(CtlMsg{Type: "gameEnded"})
		return err
	}
	a.mu.Lock()
	peer = r.peer // (gone meanwhile?)
	a.mu.Unlock()
	peer.SendCtl(CtlMsg{Type: "start", Text: token})
	return nil
}

// unready (joiner): the next game needs our Ready again; the host cannot
// start one on our computer without it. Call with a.mu held.
func (a *App) unready(r *room) {
	if !r.myReady {
		return
	}
	r.myReady = false
	if peer := r.peer; peer != nil {
		go peer.SendCtl(CtlMsg{Type: "ready", Ready: false})
	}
}

func (a *App) launchGame(r *room) (err error) {
	defer func() {
		a.mu.Lock()
		r.launching = false
		if err != nil && !r.isHost {
			a.unready(r) // (else the host could have us try again and again)
		}
		a.mu.Unlock()
	}()
	s := a.settings.Get()
	err = gameNotReady(s.GamePath)
	if err == nil {
		err = modNotReady(s.GamePath)
	}
	if err != nil {
		a.mu.Lock()
		a.setErr(asMsg(err))
		a.mu.Unlock()
		return err
	}
	a.mu.Lock()
	ini := coopIni{PlayerName: s.PlayerName, Character: r.myChar, PeerCharacter: r.peerChar, Voice: r.myVoice, PeerVoice: r.peerVoice, PeerName: r.peerName, WasHost: r.isHost, Lang: s.Language, NoRevive: r.noRevive,
		FollowMaps: followMaps(s.GamePath)}
	var startProblem *Msg
	ini.gameStart, startProblem = roomStart(s.GamePath, r.start, r.peerPK)
	fromShared := startProblem == nil && strings.HasPrefix(r.start, "save:")
	if r.rejoin {
		// back into a running game: on the host's map, from our last shared
		// save (the mod loads it); the host's progress comes from its game
		ini.gameStart, startProblem = gameStart{Map: defaultMap}, nil
		ini.Rejoin = true
		fromShared = false
		if r.rejoinMap != "" {
			if _, e := os.Stat(filepath.Join(s.GamePath, "Maps", r.rejoinMap+".unr")); e == nil {
				ini.Map = r.rejoinMap + ".unr"
			}
		}
		if rejoinSaveExists(r.startedAt) {
			ini.GState = "LOADSAVE"
			ini.Map = loadingMap(s.GamePath, ini.Map)
		}
	}
	br := r.br
	start, partner := r.start, r.peerPK
	a.mu.Unlock()
	player := "P2"
	if r.isHost {
		player = "P1"
	}
	if startProblem == nil && fromShared {
		// our own copy of the last shared save into our save slot
		if e := restoreSharedSave(start, partner, player); e != nil {
			log.Println("shared save: restore failed:", e)
			startProblem = M("err.saveMismatch")
		}
	}
	if startProblem != nil {
		err = UIError{startProblem}
	} else {
		if r.isHost {
			ini.Host, ini.Port = "0.0.0.0", hostGamePort
		} else {
			ini.Host, ini.Port = "127.0.0.1", clientProxyPort
		}
		// one bridge per session: a game started again uses it again
		err = gamePortFree(r.isHost)
		if br == nil && err == nil {
			onLocal := func(cmd string) { a.onLocalGame(r, cmd) }
			if r.isHost {
				br, err = startHostBridge(onLocal)
			} else {
				br, err = startClientBridge(onLocal)
			}
			if err == nil {
				a.mu.Lock()
				if a.room == r && r.br == nil {
					r.br = br
				} else {
					br.Close()
					br = r.br
				}
				a.mu.Unlock()
			}
		}
	}
	if err == nil {
		a.mu.Lock()
		if a.room != r { // we left while the game was being prepared
			a.mu.Unlock()
			if br != nil {
				br.Close()
			}
			return nil
		}
		switch {
		case r.alone || r.hostAlone || (!r.isHost && !r.started):
			// not after the host chose to play on alone or its game ended (it
			// may have come in while this game was being prepared)
			br.Tell("GONE")
		case r.peer != nil:
			br.SetLink(r.peer)
		case !r.lost:
			br.Tell("GONE") // they left meanwhile
		}
		// (first: the game may be gone again before Start returns)
		r.inGame = true
		a.status = M("status.gameRunning")
		a.mu.Unlock()
		err = a.game.Start(s.GamePath, player, ini, func() {
			a.mu.Lock()
			r.inGame = false
			var peer *peerLink
			var br *gameBridge
			var pending *peerLink
			guestGone, again := false, false
			if a.room == r {
				a.status = M("status.gameEnded")
				if r.isHost && r.started {
					// the host's game is the session: it ends with it
					if r.token != "" {
						r.endedToken = r.token
					}
					r.started, r.token, r.lost, r.alone = false, "", false, false
					r.peerReady = false // (they press Ready again, see "gameEnded")
					peer, br = r.peer, r.br
					r.br = nil
					pending, r.pending = r.pending, nil
					if peer == nil {
						r.info.Players = 1
					}
				} else if !r.isHost && r.started {
					// our game is gone: the host's game pauses at once
					peer, guestGone = r.peer, true
					again = r.endedWhileLoading(time.Now())
				}
				if !r.isHost {
					a.unready(r)
				}
			}
			a.mu.Unlock()
			if pending != nil {
				pending.Close()
			}
			if peer != nil {
				if guestGone {
					peer.SendCtl(CtlMsg{Type: "gameGone"})
					if again {
						log.Println("rejoin: our game ended while it loaded a save, starting it again")
						_ = a.RelaunchGame()
					}
				} else {
					peer.SendCtl(CtlMsg{Type: "gameEnded"})
				}
			}
			if br != nil {
				br.Close()
				a.goOnFromSave(r)
			}
		})
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if err == nil && a.room != r {
		a.game.Stop() // we left while it was starting
		return nil
	}
	if err != nil {
		r.inGame = false
		if ue, ok := err.(UIError); ok {
			a.setErr(ue.Msg)
		} else {
			a.setErr(M("err.launchFailed", "detail", err.Error()))
		}
		return err
	}
	r.rejoin = false
	return nil
}

// StartSolo launches the normal single-player game (no co-op session).
func (a *App) StartSolo(start string) error {
	s := a.settings.Get()
	if err := gameNotReady(s.GamePath); err != nil {
		return err
	}
	if err := modNotReady(s.GamePath); err != nil {
		return err
	}
	a.mu.Lock()
	if a.mode != "idle" {
		a.mu.Unlock()
		return E("err.leaveLobbyFirst")
	}
	a.mu.Unlock()
	if start == "" {
		start = "new"
	}
	valid := false
	for _, o := range startOptions(s.GamePath) {
		if o.ID == start {
			valid = true
		}
	}
	if !valid {
		return E("err.badStartPoint")
	}
	ini := coopIni{Host: "0.0.0.0", Port: hostGamePort, PlayerName: s.PlayerName, Character: s.Character, Voice: s.Voice, Solo: true, Lang: s.Language}
	var ok bool
	ini.gameStart, ok = resolveStart(s.GamePath, start)
	if !ok {
		return E("err.badStartPoint")
	}
	err := a.game.Start(s.GamePath, "P1", ini, func() {
		a.mu.Lock()
		a.status = M("status.gameEnded")
		a.mu.Unlock()
	})
	if err != nil {
		return err
	}
	a.mu.Lock()
	a.status = M("status.soloRunning")
	a.mu.Unlock()
	return nil
}

// Quit: the launcher ends. A guest whose game had started has not left for
// good: the host waits as after a crash, and Rejoin is there next time.
func (a *App) Quit() {
	a.mu.Lock()
	r := a.room
	if r == nil || r.isHost || !r.started || r.hostAlone || !validToken(r.token) {
		a.mu.Unlock()
		a.Leave()
		return
	}
	a.noteSession(r)
	a.room = nil
	a.mode = "idle"
	a.mu.Unlock()
	log.Println("rejoin: the launcher ends, the way back stays open")
	a.closeRoom(r)
}

// Leave: out of the lobby or session for good.
func (a *App) Leave() {
	a.mu.Lock()
	r := a.room
	a.room = nil
	a.mode = "idle"
	a.status = nil
	if a.stopHost != nil {
		a.stopHost()
		a.stopHost = nil
	}
	if a.joinTimer != nil {
		a.joinTimer.Stop()
	}
	if r == nil {
		a.mu.Unlock()
		return
	}
	peer, started, lost, token, info := r.peer, r.started, r.lost, r.token, r.info
	a.mu.Unlock()
	if !r.isHost && started {
		// leaving for good: the host need not wait for us
		clearRejoin()
		if lost && validToken(token) {
			_ = a.nc.SendSignal(r.hostPK, Signal{Type: "resume-bye", Token: token})
		}
	}
	if peer != nil {
		peer.SendCtl(CtlMsg{Type: "leave"})
		time.Sleep(150 * time.Millisecond)
	}
	a.closeRoom(r)
	if r.isHost {
		info.Closed = true
		go func() { _ = a.nc.PublishLobby(info) }()
	}
}

// ---------- state for the UI ----------

type UIState struct {
	Settings    Settings      `json:"settings"`
	GameFound   bool          `json:"gameFound"`
	Mode        string        `json:"mode"`
	Status      *Msg          `json:"status"`
	Error       *Msg          `json:"error"`
	Lobbies     []LobbyInfo   `json:"lobbies"`
	Refreshing  bool          `json:"refreshing"`
	LastScan    int64         `json:"lastScan"`
	Room        *UIRoom       `json:"room"`
	Characters  []Character   `json:"characters"`
	GameRunning bool          `json:"gameRunning"`
	Extended    ExtendedInfo  `json:"extended"` // the Extended Mod in the game folder
	Version     string        `json:"version"`
	ModBuild    ModBuildState `json:"modBuild"`
	Starts      []StartOption `json:"starts"`             // start points for solo
	Saves       []StartOption `json:"saves"`              // our shared saves
	Rejoin      string        `json:"rejoin,omitempty"`   // host of a session that waits for us
	RejoinID    string        `json:"rejoinId,omitempty"` // ... its lobby's id: full for others, not for us
	Update      UpdateState   `json:"update"`

	Places map[string]string `json:"places"` // map file -> its name in our language
}

type UIRoom struct {
	Name         string        `json:"name"`
	IsHost       bool          `json:"isHost"`
	Locked       bool          `json:"locked"`
	Connected    bool          `json:"connected"`
	InGame       bool          `json:"inGame"`
	Players      []Player      `json:"players"`
	MyChar       string        `json:"myChar"`
	MyVoice      int           `json:"myVoice"`
	MyReady      bool          `json:"myReady"`
	AllReady     bool          `json:"allReady"`
	Chat         []ChatLine    `json:"chat"`
	Start        string        `json:"start"`
	Starts       []StartOption `json:"starts,omitempty"`       // host only
	StartOK      bool          `json:"startOk"`                // the start point can be started here
	StartProblem *Msg          `json:"startProblem,omitempty"` // why not
	Revive       bool          `json:"revive"`                 // reviving with a spell allowed
	Started      bool          `json:"started"`                // a game of this session runs
	Lost         bool          `json:"lost"`                   // the link broke during the game
	Alone        bool          `json:"alone"`                  // host plays on alone
	HostEnded    bool          `json:"hostEnded"`              // joiner: the host's game is over, ours still runs
	Relaunch     bool          `json:"relaunch"`               // joiner: our game is gone, can start it again
	PeerName     string        `json:"peerName"`
}

func (a *App) State() UIState {
	s := a.settings.Get()
	s.SecretKey = ""
	mb := mods.Ensure(s.GamePath, a.game.Running())
	a.mu.Lock()
	defer a.mu.Unlock()
	st := UIState{
		ModBuild: mb,
		Settings: s, GameFound: isGameRoot(s.GamePath), Extended: detectExtended(s.GamePath), Mode: a.mode,
		Status: a.status, Error: a.errMsg, Lobbies: a.lobbies,
		Refreshing: a.refreshing, Characters: characters, GameRunning: a.game.Running(),
		Version: version, Starts: startOptions(s.GamePath), Saves: sharedStarts(), Update: updates.State(), Places: placeNames(s.Language),
	}
	if !a.lastScan.IsZero() {
		st.LastScan = a.lastScan.Unix()
	}
	if st.Lobbies == nil {
		st.Lobbies = []LobbyInfo{}
	}
	if a.mode == "idle" && !a.rejoinSeen.IsZero() && time.Since(a.rejoinSeen) < probeValidFor {
		st.Rejoin, st.RejoinID = a.rejoinName, a.rejoinID
		if st.Rejoin == "" {
			st.Rejoin = "?"
		}
	}
	if r := a.room; r != nil {
		ur := &UIRoom{Name: r.info.Name, IsHost: r.isHost, Locked: r.info.Locked, Connected: r.connected, InGame: r.inGame,
			MyChar: r.myChar, MyVoice: r.myVoice, MyReady: r.myReady, AllReady: r.connected && r.myReady && r.peerReady,
			Chat: append([]ChatLine{}, r.chat...), Start: r.start, Revive: !r.noRevive,
			Started: r.started, Lost: r.lost, Alone: r.alone,
			HostEnded: !r.isHost && r.inGame && !r.started,
			Relaunch:  !r.isHost && r.started && !r.startDue && !r.inGame && r.connected && !r.lost, PeerName: r.peerName}
		if ur.Start == "" {
			ur.Start = "new"
		}
		_, ur.StartProblem = roomStart(s.GamePath, ur.Start, r.peerPK)
		ur.StartOK = ur.StartProblem == nil
		if r.isHost {
			ur.Starts = lobbyStartOptions(s.GamePath)
		}
		me := Player{Name: s.PlayerName, Character: r.myChar, IsHost: r.isHost, IsYou: true, Ready: r.myReady}
		other := Player{Name: r.peerName, Character: r.peerChar, IsHost: !r.isHost, Ready: r.peerReady}
		if r.isHost {
			ur.Players = append(ur.Players, me)
			if r.connected {
				ur.Players = append(ur.Players, other)
			}
		} else {
			if r.connected {
				ur.Players = append(ur.Players, other)
			}
			ur.Players = append(ur.Players, me)
		}
		st.Room = ur
	}
	return st
}

func (a *App) ClearError() {
	a.mu.Lock()
	a.errMsg = nil
	a.mu.Unlock()
}

// CanUpdate: the launcher may only replace itself while nothing runs.
func (a *App) CanUpdate() error {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.mode != "idle" || a.game.Running() {
		return E("update.notNow")
	}
	return nil
}
