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
	offer     string
	answer    string
	answered  bool
	peerName  string
	peerChar  string
	connected bool
	inGame    bool

	// Per-lobby choice: starts with the profile character, can be changed
	// for this round without touching the profile. Locked while ready.
	myChar    string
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
	startedAt    time.Time // joiner: when the host started the game (saves from before are not this game's)
	lost         bool      // the link broke during the game: waiting / reconnecting
	lostAt       time.Time //
	alone        bool      // host: plays on alone, no rejoin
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
		if c < 32 || c == 0x7f || (c >= 0x80 && c < 0xa0) || c == 0x202e || c == 0x202d {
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

	mode       string // idle | joining | lobby
	room       *room
	lobbies    []LobbyInfo
	refreshing bool
	lastScan   time.Time
	status     *Msg
	errMsg     *Msg
	stopHost   context.CancelFunc
	joinTimer  *time.Timer

	rejoinSeen time.Time // the host of our saved session still waits (probe answer)
	rejoinName string

	joinLimit rateLimiter             // all join requests together
	chatLimit rateLimiter             // our own chat messages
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
	a := &App{ctx: ctx, settings: st, nc: nc, mode: "idle", joinLimit: newLimiter(10.0/60, 10), chatLimit: newLimiter(2, 5)}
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
	a.errMsg = nil
	a.status = M("status.preparing")
	a.mu.Unlock()

	go func() {
		link, offer, err := newJoinerLink(s.ExtraICE)
		if err != nil {
			a.failJoin(M("err.prepareFailed", "detail", err.Error()))
			return
		}
		r := &room{info: info, hostPK: hostPK, peer: link, peerPK: hostPK, peerName: info.HostName, myChar: s.Character}
		a.setupLinkHandlers(r, link)
		a.mu.Lock()
		if a.mode != "joining" { // cancelled meanwhile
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
				a.failJoin(M("err.hostTimeout"))
			}
		})
		a.mu.Unlock()
		req := Signal{
			Type: "join", Name: s.PlayerName, Character: s.Character,
			Password: password, SDP: offer,
		}
		if err := a.nc.SendSignal(hostPK, req); err != nil {
			a.failJoin(M("err.sendFailed", "detail", err.Error()))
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
)

func (a *App) failJoin(msg *Msg) {
	a.mu.Lock()
	r := a.room
	a.room = nil
	a.mode = "idle"
	a.status = nil
	a.setErr(msg)
	if a.joinTimer != nil {
		a.joinTimer.Stop()
	}
	a.mu.Unlock()
	closeRoom(r)
}

// closeRoom ends the links and the bridge of a room that is no longer ours.
func closeRoom(r *room) {
	if r == nil {
		return
	}
	for _, l := range []*peerLink{r.peer, r.pending} {
		if l != nil {
			l.Close()
		}
	}
	if r.br != nil {
		r.br.Tell("GONE") // the game stops waiting for the partner
		r.br.Close()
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
		ok := a.mode == "joining" && r != nil && r.hostPK == from && !r.answered
		if ok {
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
			a.failJoin(M("err.rejected." + reason))
			return
		}
		if err := r.peer.AcceptAnswer(sig.SDP); err != nil {
			a.failJoin(M("err.badAnswer", "detail", err.Error()))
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
	// Limit join attempts (also slows down password guessing): a few per
	// player and a cap for everyone together.
	if !a.joinLimit.allow() {
		a.mu.Unlock()
		log.Println("join request dropped: too many requests")
		return
	}
	reject := ""
	if r.banned[from] {
		// Answer kicked players right away (they would otherwise wait for
		// the timeout); the global join limit above still applies.
		a.mu.Unlock()
		log.Println("join request from a kicked player: rejected")
		_ = a.nc.SendSignal(from, Signal{Type: "reject", Reason: "kicked"})
		return
	}
	if r.peer != nil && r.peerPK == from && !r.connected {
		if sig.SDP == r.offer {
			// the same request again: our answer got lost on the relays
			answer := r.answer
			a.mu.Unlock()
			log.Println("join request repeated: answer sent again")
			_ = a.nc.SendSignal(from, Signal{Type: "answer", SDP: answer})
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
	if !a.peerLimit(from) {
		a.mu.Unlock()
		return
	}
	switch {
	case r.peer != nil && r.peerPK != from:
		reject = "full"
	case r.password != "" && subtle.ConstantTimeCompare([]byte(r.password), []byte(sig.Password)) != 1:
		reject = "badPassword"
	}
	a.mu.Unlock()
	if reject != "" {
		_ = a.nc.SendSignal(from, Signal{Type: "reject", Reason: reject})
		return
	}

	extra := a.settings.Get().ExtraICE
	link, answer, err := newHostLink(extra, sig.SDP, func(l *peerLink) { a.setupLinkHandlers(r, l) })
	if err != nil {
		_ = a.nc.SendSignal(from, Signal{Type: "reject", Reason: "hostError"})
		return
	}
	a.mu.Lock()
	if a.room != r || r.peer != nil {
		a.mu.Unlock()
		link.Close()
		return
	}
	r.peer = link
	r.peerPK = from
	r.offer, r.answer = sig.SDP, answer
	r.peerName = cleanName(sig.Name, 20)
	r.peerChar = sig.Character
	if !validCharacter(r.peerChar) {
		r.peerChar = "harry"
	}
	a.status = M("status.peerConnecting", "name", r.peerName)
	a.mu.Unlock()
	_ = a.nc.SendSignal(from, Signal{Type: "answer", SDP: answer})
}

func (a *App) setupLinkHandlers(r *room, l *peerLink) {
	l.onState = func(connected bool) {
		if connected {
			a.onConnected(r, l)
		} else {
			a.onDisconnected(r, l)
		}
	}
	l.onCtl = func(m CtlMsg) { a.onCtl(r, m) }
}

func (a *App) onConnected(r *room, l *peerLink) {
	a.mu.Lock()
	if a.room == r && r.lost && l == r.pending {
		if l.ctl == nil { // the control channel may open a moment later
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
	if r.peer == nil || r.peer.ctl == nil {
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
	hello := CtlMsg{Type: "hello", Character: r.myChar, Ready: r.myReady}
	start := ""
	revive := ""
	if r.isHost {
		start = r.start
		revive = reviveText(!r.noRevive)
	}
	a.mu.Unlock()
	hello.Name = a.settings.Get().PlayerName
	go func() {
		// give the ctl channel a moment to be open on both sides
		for i := 0; i < 50; i++ {
			if peer.ctlOpen() {
				break
			}
			time.Sleep(100 * time.Millisecond)
		}
		peer.SendCtl(hello)
		if start != "" {
			peer.SendCtl(CtlMsg{Type: "startpoint", Text: start})
		}
		if revive != "" {
			peer.SendCtl(CtlMsg{Type: "revive", Text: revive})
		}
	}()
	a.republish()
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
	a.peerGone(r)
}

// peerGone: the partner left (or the lobby link broke before a game).
func (a *App) peerGone(r *room) {
	a.mu.Lock()
	if a.room != r {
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
		r.info.Players = 1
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
		a.failJoin(M("err.directFailed"))
	} else {
		a.failJoin(M("err.connectionLost"))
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
		if n := cleanName(m.Name, 20); n != "" {
			r.peerName = n
		}
		if validCharacter(m.Character) {
			r.peerChar = m.Character
		}
		r.peerReady = m.Ready
	case "character":
		if validCharacter(m.Character) {
			r.peerChar = m.Character
		}
	case "ready":
		r.peerReady = m.Ready
	case "start":
		// only follow the host if we pressed Ready ourselves
		if !r.isHost && r.myReady && !r.inGame {
			r.hostAlone = false
			if validToken(m.Text) {
				r.token = m.Text
				r.started = true
				r.startedAt = time.Now()
				saveRejoin(rejoinRecord{HostPK: r.hostPK, HostName: r.peerName, LobbyName: r.info.Name,
					Token: r.token, Character: r.myChar, At: time.Now().Unix(), Since: r.startedAt.Unix()})
			}
			go a.launchGame(r)
		}
	case "rejoinReq": // the partner's game is gone, they want back in
		if r.isHost && r.started && !r.alone && r.br != nil && r.peer != nil {
			peer, mp := r.peer, r.br.LastMap()
			go peer.SendCtl(CtlMsg{Type: "rejoinOk", Text: mp})
		} else if r.isHost && r.peer != nil {
			peer := r.peer
			go peer.SendCtl(CtlMsg{Type: "alone"})
		}
	case "rejoinOk":
		// the host's map may be unknown yet (its launcher started anew and
		// no state came since): the saved game brings its own map then
		if !r.isHost && r.started && !r.inGame && (m.Text == "" || mapNameRe.MatchString(m.Text)) {
			r.rejoinMap = m.Text
			r.rejoin = true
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
		if r.isHost && r.br != nil {
			r.br.Tell("AWAY")
		}
	case "gameEnded": // the host's game ended
		if !r.isHost {
			r.started, r.token, r.rejoin = false, "", false
			clearRejoin()
			if r.br != nil {
				r.br.Tell("GONE")
			}
		}
	case "startpoint":
		if !r.isHost && validStartSyntax(m.Text) {
			if r.start != m.Text {
				r.myReady = false // the host waits for us to confirm again
			}
			r.start = m.Text
		}
	case "revive":
		if !r.isHost && (m.Text == "1" || m.Text == "0") {
			r.noRevive = m.Text == "0"
		}
	case "chat":
		if txt := cleanChat(m.Text); txt != "" {
			r.addChat(ChatLine{From: r.peerName, Text: txt})
		}
	case "kick":
		if !r.isHost {
			go a.failJoin(M("err.rejected.kicked"))
		}
	case "leave":
		if !r.isHost {
			clearRejoin()
		}
		go a.peerGone(r)
	}
}

// ---------- lobby actions ----------

// SetLobbyCharacter changes the character for this lobby only.
func (a *App) SetLobbyCharacter(id string) error {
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
	r.myChar = id
	peer := r.peer
	a.mu.Unlock()
	if peer != nil {
		peer.SendCtl(CtlMsg{Type: "character", Character: id})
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
	if ready && !r.isHost {
		start := r.start
		if start == "" {
			start = "new"
		}
		if _, _, _, p := roomStart(a.settings.Get().GamePath, start, r.peerPK); p != nil {
			a.mu.Unlock()
			return UIError{p}
		}
	}
	r.myReady = ready
	peer := r.peer
	a.mu.Unlock()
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
	a.peerGone(r)
	a.mu.Lock()
	if a.room == r {
		a.status = M("status.kicked", "name", name)
	}
	a.mu.Unlock()
	return nil
}

func (a *App) SetCharacter(id string) error {
	if !validCharacter(id) {
		return E("err.unknownCharacter")
	}
	// Profile character only; a running lobby has its own choice.
	return a.settings.Update(func(s *Settings) { s.Character = id })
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
	r.token = newToken()
	r.started = true
	r.alone, r.lost = false, false
	token := r.token
	a.mu.Unlock()
	if err := a.launchGame(r); err != nil {
		a.mu.Lock()
		r.started, r.token = false, ""
		a.mu.Unlock()
		return err
	}
	r.peer.SendCtl(CtlMsg{Type: "start", Text: token})
	return nil
}

func (a *App) launchGame(r *room) error {
	s := a.settings.Get()
	if mods.Busy() {
		err := E("err.modBuilding")
		a.mu.Lock()
		a.setErr(asMsg(err))
		a.mu.Unlock()
		return err
	}
	if err := gameNotReady(s.GamePath); err != nil {
		a.mu.Lock()
		a.setErr(asMsg(err))
		a.mu.Unlock()
		return err
	}
	var err error
	a.mu.Lock()
	ini := coopIni{PlayerName: s.PlayerName, Character: r.myChar, PeerCharacter: r.peerChar, PeerName: r.peerName, WasHost: r.isHost, Lang: s.Language, NoRevive: r.noRevive,
		FollowMaps: followMaps(s.GamePath)}
	var startProblem *Msg
	ini.Map, ini.StartGState, ini.StartSpells, startProblem = roomStart(s.GamePath, r.start, r.peerPK)
	fromShared := startProblem == nil && strings.HasPrefix(r.start, "save:")
	if r.rejoin {
		// back into a running game: on the host's map, from our last shared
		// save (the mod loads it); the host's progress comes with the map
		ini.Map, ini.StartGState, ini.StartSpells, startProblem = defaultMap, "", "", nil
		fromShared = false
		if r.rejoinMap != "" {
			if _, e := os.Stat(filepath.Join(s.GamePath, "Maps", r.rejoinMap+".unr")); e == nil {
				ini.Map = r.rejoinMap + ".unr"
			}
		}
		if rejoinSaveExists(r.startedAt) {
			ini.StartGState = "LOADSAVE"
		}
	}
	br := r.br
	peer := r.peer
	a.mu.Unlock()
	player := "P2"
	if r.isHost {
		player = "P1"
	}
	if startProblem == nil && fromShared {
		// our own copy of the last shared save into our save slot
		if e := restoreSharedSave(player); e != nil {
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
		if err == nil && br != nil {
			// not after the host chose to play on alone (it may have come in
			// while this game was being prepared)
			a.mu.Lock()
			ended := a.room != r || r.alone || r.hostAlone
			a.mu.Unlock()
			if !ended {
				br.SetLink(peer)
			}
		}
	}
	if err == nil {
		err = a.game.Start(s.GamePath, player, ini, func() {
			a.mu.Lock()
			r.inGame = false
			var peer *peerLink
			var br *gameBridge
			guestGone := false
			if a.room == r {
				a.status = M("status.gameEnded")
				if r.isHost && r.started {
					// the host's game is the session: it ends with it
					r.started, r.token, r.lost, r.alone = false, "", false, false
					peer, br = r.peer, r.br
					r.br = nil
				} else if !r.isHost && r.started {
					// our game is gone: the host's game pauses at once
					peer, guestGone = r.peer, true
				}
			}
			a.mu.Unlock()
			if peer != nil {
				if guestGone {
					peer.SendCtl(CtlMsg{Type: "gameGone"})
				} else {
					peer.SendCtl(CtlMsg{Type: "gameEnded"})
				}
			}
			if br != nil {
				br.Close()
			}
		})
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if err != nil {
		if ue, ok := err.(UIError); ok {
			a.setErr(ue.Msg)
		} else {
			a.setErr(M("err.launchFailed", "detail", err.Error()))
		}
		return err
	}
	r.inGame = true
	r.rejoin = false
	a.status = M("status.gameRunning")
	return nil
}

// StartSolo launches the normal single-player game (no co-op session).
func (a *App) StartSolo(start string) error {
	s := a.settings.Get()
	if mods.Busy() {
		return E("err.modBuilding")
	}
	if err := gameNotReady(s.GamePath); err != nil {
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
	ini := coopIni{Host: "0.0.0.0", Port: hostGamePort, PlayerName: s.PlayerName, Character: s.Character, Solo: true, Lang: s.Language}
	var ok bool
	ini.Map, ini.StartGState, ini.StartSpells, ok = resolveStart(s.GamePath, start)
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
	a.mu.Unlock()
	if r == nil {
		return
	}
	if !r.isHost && r.started {
		// leaving for good: the host need not wait for us
		clearRejoin()
		if r.lost && validToken(r.token) {
			_ = a.nc.SendSignal(r.hostPK, Signal{Type: "resume-bye", Token: r.token})
		}
	}
	if r.peer != nil {
		r.peer.SendCtl(CtlMsg{Type: "leave"})
		time.Sleep(150 * time.Millisecond)
	}
	closeRoom(r)
	if r.isHost {
		info := r.info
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
	Starts      []StartOption `json:"starts"`           // start points for solo
	Rejoin      string        `json:"rejoin,omitempty"` // host of a session that waits for us
	Update      UpdateState   `json:"update"`
}

type UIRoom struct {
	Name         string        `json:"name"`
	IsHost       bool          `json:"isHost"`
	Locked       bool          `json:"locked"`
	Connected    bool          `json:"connected"`
	InGame       bool          `json:"inGame"`
	Players      []Player      `json:"players"`
	MyChar       string        `json:"myChar"`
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
		Version: version, Starts: startOptions(s.GamePath), Update: updates.State(),
	}
	if !a.lastScan.IsZero() {
		st.LastScan = a.lastScan.Unix()
	}
	if st.Lobbies == nil {
		st.Lobbies = []LobbyInfo{}
	}
	if a.mode == "idle" && !a.rejoinSeen.IsZero() && time.Since(a.rejoinSeen) < probeValidFor {
		st.Rejoin = a.rejoinName
		if st.Rejoin == "" {
			st.Rejoin = "?"
		}
	}
	if r := a.room; r != nil {
		ur := &UIRoom{Name: r.info.Name, IsHost: r.isHost, Locked: r.info.Locked, Connected: r.connected, InGame: r.inGame,
			MyChar: r.myChar, MyReady: r.myReady, AllReady: r.connected && r.myReady && r.peerReady,
			Chat: append([]ChatLine{}, r.chat...), Start: r.start, Revive: !r.noRevive,
			Started: r.started, Lost: r.lost, Alone: r.alone,
			Relaunch: !r.isHost && r.started && !r.inGame && r.connected && !r.lost, PeerName: r.peerName}
		if ur.Start == "" {
			ur.Start = "new"
		}
		_, _, _, ur.StartProblem = roomStart(s.GamePath, ur.Start, r.peerPK)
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
