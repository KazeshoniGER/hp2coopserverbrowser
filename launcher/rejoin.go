package main

import (
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"log"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// Getting back into a running co-op game.
//
// Stage 1: the connection to the partner breaks while the games run (the
// internet was gone for a moment). Both games keep running; the joiner's
// launcher builds a new connection to the host by itself, the bridges to
// the games stay, and the games carry on when packets flow again.
//
// Stage 2: the joiner's game or launcher is gone. The host waits (or
// chooses to play on alone, in the game's ESC menu or here); the joiner
// gets "Rejoin" and starts on the host's map from the last shared save.
//
// Only the partner of this session can come back: the host takes a resume
// request only from the partner's key and with the secret both launchers
// got when the game started. A stranger who knows neither gets no answer.

const (
	waitForRejoin   = 30 * time.Minute // the host waits this long at most
	reconnectFor    = 2 * time.Minute  // the joiner tries this long by itself
	answerTime      = 12 * time.Second // an answered connection may take so long to come up
	reconnectEvery  = 8 * time.Second
	lostGrace       = 5 * time.Second // a link may recover by itself
	probeEvery      = 20 * time.Second
	probeValidFor   = 60 * time.Second
	resumeTokenSize = 16
)

func newToken() string {
	b := make([]byte, resumeTokenSize)
	if _, err := rand.Read(b); err != nil {
		return ""
	}
	return hex.EncodeToString(b)
}

func validToken(t string) bool {
	if len(t) != resumeTokenSize*2 {
		return false
	}
	_, err := hex.DecodeString(t)
	return err == nil
}

func tokenMatch(a, b string) bool {
	return a != "" && subtle.ConstantTimeCompare([]byte(a), []byte(b)) == 1
}

// ---------- the joiner's record of the session ----------

type rejoinRecord struct {
	HostPK    string `json:"hostPk"`
	HostName  string `json:"hostName"`
	LobbyName string `json:"lobby"`
	Token     string `json:"token"`
	Character string `json:"character"`
	Voice     int    `json:"voice,omitempty"`
	At        int64  `json:"at"`    // last time the session was known to run
	Since     int64  `json:"since"` // when the host started the game
}

func rejoinPath() string {
	return filepath.Join(settingsDir(), "rejoin"+profileSuffix+".json")
}

func saveRejoin(r rejoinRecord) {
	b, _ := json.Marshal(r)
	if err := writeFileAll(rejoinPath(), b); err != nil {
		log.Println("rejoin: could not save the session:", err)
	}
}

func loadRejoin() (rejoinRecord, bool) {
	var r rejoinRecord
	b, err := os.ReadFile(rejoinPath())
	if err != nil || json.Unmarshal(b, &r) != nil {
		return r, false
	}
	if !validToken(r.Token) || len(r.HostPK) != 64 || time.Since(time.Unix(r.At, 0)) > waitForRejoin {
		return r, false
	}
	return r, true
}

// noteSession (joiner): the session we are in still runs. The way back stays
// open for waitForRejoin after the last note. Call with a.mu held.
func (a *App) noteSession(r *room) {
	if r.isHost || !r.started || !r.connected || r.hostAlone || !validToken(r.token) {
		return
	}
	saveRejoin(rejoinRecord{HostPK: r.hostPK, HostName: r.peerName, LobbyName: r.info.Name,
		Token: r.token, Character: r.myChar, Voice: r.myVoice, At: time.Now().Unix(), Since: r.startedAt.Unix()})
}

// offerTag names an offer in its answer: one to an earlier offer of ours does
// not fit the connection we build now.
func offerTag(sdp string) string {
	sum := sha256.Sum256([]byte(sdp))
	return hex.EncodeToString(sum[:8])
}

func clearRejoin() { _ = os.Remove(rejoinPath()) }

// ---------- link trouble during a game ----------

// linkTrouble: the link of a started game went down. Give it a moment to
// recover; then the host waits for the partner and the joiner reconnects.
func (a *App) linkTrouble(r *room, l *peerLink) {
	// the game pauses at once; it goes on when the partner's data arrives again
	a.mu.Lock()
	if a.room == r && r.peer == l && r.br != nil && !r.alone {
		r.br.Tell("AWAY")
	}
	a.mu.Unlock()
	time.AfterFunc(lostGrace, func() {
		a.mu.Lock()
		if a.room != r || r.peer != l || l.Up() || r.lost {
			a.mu.Unlock()
			return
		}
		r.lost = true
		r.lostAt = time.Now()
		r.connected = false
		r.peer = nil
		r.offer, r.answer, r.answered = "", "", false
		if r.br != nil {
			r.br.SetLink(nil)
		}
		host := r.isHost
		name := r.peerName
		since := r.lostAt
		if host {
			a.status = M("status.peerLostWaiting", "name", name)
		} else {
			a.status = M("status.reconnecting", "name", name)
		}
		a.mu.Unlock()
		go l.Close()
		log.Println("link lost during the game; host:", host)
		if host {
			go a.waitTimeout(r, since)
		} else {
			go a.reconnect(r, reconnectFor)
		}
	})
}

// waitTimeout ends the host's wait after waitForRejoin; since: the loss it
// belongs to (a later one has its own).
func (a *App) waitTimeout(r *room, since time.Time) {
	select {
	case <-a.ctx.Done():
		return
	case <-time.After(waitForRejoin):
	}
	a.mu.Lock()
	still := a.room == r && r.lost && !r.alone && r.lostAt.Equal(since)
	a.mu.Unlock()
	if still {
		log.Println("rejoin: waited long enough, playing on alone")
		a.PlayAlone()
	}
}

// PlayAlone: the host stops waiting for the partner; nobody can rejoin.
func (a *App) PlayAlone() error {
	a.mu.Lock()
	r := a.room
	if r == nil || !r.isHost || !r.started {
		a.mu.Unlock()
		return nil
	}
	if r.alone {
		a.mu.Unlock()
		return nil
	}
	r.alone = true
	r.token, r.endedToken = "", r.token
	wasLost := r.lost
	r.lost = false
	br, peer, pending := r.br, r.peer, r.pending
	r.pending = nil
	a.status = M("status.playingAlone")
	a.mu.Unlock()
	if pending != nil {
		// a rejoin under way: its link goes; the partner's next request is
		// refused (resume-no)
		go pending.Close()
	}
	if br != nil {
		// no game data in either direction from now on: a guest game still
		// starting (a rejoin under way) cannot reach ours any more
		br.SetLink(nil)
		br.Tell("GONE")
	}
	// the partner's launcher still connected (only their game is gone)
	if peer != nil && !wasLost {
		peer.SendCtl(CtlMsg{Type: "alone"})
	}
	return nil
}

// onLocalGame handles a launcher message from our own game.
func (a *App) onLocalGame(r *room, cmd string) {
	if m, ok := strings.CutPrefix(cmd, "SAVED|"); ok { // a shared save was made
		a.keepSharedSave(r, m)
		return
	}
	switch cmd {
	case "LOADING", "LOADED":
		a.mu.Lock()
		r.loading = time.Time{}
		if cmd == "LOADING" && !r.isHost {
			r.loading = time.Now()
		}
		a.mu.Unlock()
	case "SOLO": // ESC menu: play on alone
		a.mu.Lock()
		ok := a.room == r && r.isHost
		a.mu.Unlock()
		if ok {
			a.PlayAlone()
		}
	}
}

// endedWhileLoading: our game is gone in the middle of a common load, so it
// is started again by itself, once in a while only. (a.mu is held.)
func (r *room) endedWhileLoading(now time.Time) bool {
	ok := !r.loading.IsZero() && now.Sub(r.loading) < loadingTime &&
		(r.broughtBack.IsZero() || now.Sub(r.broughtBack) > broughtBackEvery)
	r.loading = time.Time{}
	if ok {
		r.broughtBack = now
	}
	return ok
}

const (
	loadingTime      = time.Minute
	broughtBackEvery = 2 * time.Minute
)

// reconnect: the joiner asks the host for a new connection until it works
// or the time is up. Used after a link loss (game still running) and for
// "Rejoin" (game not running).
func (a *App) reconnect(r *room, until time.Duration) {
	end := time.Now().Add(until)
	extra := a.settings.Get().ExtraICE
	a.mu.Lock()
	r.tries++
	mine := r.tries
	a.mu.Unlock()
	for attempt := 1; ; attempt++ {
		a.mu.Lock()
		active := a.room == r && r.lost && r.tries == mine
		// the host has just answered: this connection gets its time
		hold := active && r.answered && time.Since(r.answeredAt) < answerTime
		a.mu.Unlock()
		if !active {
			return
		}
		if hold {
			select {
			case <-a.ctx.Done():
				return
			case <-time.After(time.Second):
			}
			attempt--
			continue
		}
		if time.Now().After(end) {
			a.giveUpRejoin(r, M("err.rejoinFailed"))
			return
		}
		link, offer, err := newJoinerLink(extra)
		if err != nil {
			log.Println("rejoin: could not prepare a connection:", err)
		} else {
			a.setupLinkHandlers(r, link)
			a.mu.Lock()
			if a.room != r || !r.lost || r.tries != mine {
				a.mu.Unlock()
				link.Close()
				return
			}
			old := r.pending
			r.pending, r.pendingOffer, r.answered = link, offer, false
			token, char, voice := r.token, r.myChar, r.myVoice
			a.mu.Unlock()
			if old != nil {
				go old.Close()
			}
			log.Println("rejoin: asking the host, attempt", attempt)
			_ = a.nc.SendSignal(r.hostPK, Signal{Type: "resume", Token: token, SDP: offer,
				Name: a.settings.Get().PlayerName, Character: char, Voice: voice})
		}
		select {
		case <-a.ctx.Done():
			return
		case <-time.After(reconnectEvery):
		}
	}
}

// giveUpRejoin: no way back now. The game hears that the partner is gone.
func (a *App) giveUpRejoin(r *room, msg *Msg) {
	a.mu.Lock()
	if a.room != r {
		a.mu.Unlock()
		return
	}
	br := r.br
	a.mu.Unlock()
	if br != nil {
		br.Tell("GONE")
	}
	a.failJoin(r, msg)
}

// onResumed: a new link of a started game is up.
func (a *App) onResumed(r *room, l *peerLink) {
	a.mu.Lock()
	if a.room != r || !r.lost {
		stale := a.room != r || r.peer != l
		a.mu.Unlock()
		if stale {
			go l.Close() // e.g. the host chose to play on alone meanwhile
		}
		return
	}
	r.lost, r.gameGone = false, false
	r.connected = true
	r.peer = l
	r.pending = nil
	if a.joinTimer != nil {
		a.joinTimer.Stop()
	}
	if r.br != nil {
		r.br.SetLink(l)
	}
	// ("rejoin" stays: the game starts from the last shared save, see launchGame)
	launch := !r.isHost && r.rejoin && !r.inGame && !r.launching
	if launch {
		r.launching = true
	} else if !r.launching {
		r.rejoin = false
	}
	a.mode = "lobby"
	a.status = M("status.reconnected", "name", r.peerName)
	a.noteSession(r)
	r.startDue = false
	words := r.settingsWords()
	a.mu.Unlock()
	log.Println("rejoin: connected again")
	go sendFirst(l, words) // (their launcher may have been started anew)
	if launch {
		go a.launchGame(r)
	}
}

// ---------- signals ----------

// handleResume (host): the partner of this session asks for a new link.
func (a *App) handleResume(from string, sig Signal) {
	if len(sig.SDP) == 0 || len(sig.SDP) > 32*1024 {
		return
	}
	a.mu.Lock()
	r := a.room
	ended := r != nil && tokenMatch(r.endedToken, sig.Token)
	if r == nil || !r.isHost || r.peerPK != from || (!tokenMatch(r.token, sig.Token) && !ended) {
		a.mu.Unlock()
		return // not our partner: no answer at all
	}
	if r.answering || !a.backLimit.allow() { // (they ask again)
		a.mu.Unlock()
		return
	}
	if ended || !r.started || r.alone || r.br == nil {
		a.mu.Unlock()
		go a.nc.SendSignal(from, Signal{Type: "resume-no", Re: offerTag(sig.SDP)})
		return
	}
	if r.pending != nil && sig.SDP == r.offer && r.answer != "" {
		// the same request again: the answer got lost
		answer, m, char, voice, noRevive := r.answer, r.br.LastMap(), r.myChar, r.myVoice, r.noRevive
		a.mu.Unlock()
		go a.nc.SendSignal(from, Signal{Type: "resume-ok", SDP: answer, Map: m, Name: a.settings.Get().PlayerName,
			Character: char, Voice: voice, NoRevive: noRevive, Re: offerTag(sig.SDP)})
		return
	}
	// The partner is back before we noticed the old link was gone (their
	// launcher was restarted): it is gone now.
	if !r.lost {
		r.lost = true
		r.lostAt = time.Now()
		r.connected = false
		if r.peer != nil {
			go r.peer.Close()
		}
		r.peer = nil
		r.br.SetLink(nil)
		go a.waitTimeout(r, r.lostAt)
	}
	old := r.pending
	r.pending = nil
	r.answering = true
	a.mu.Unlock()
	if old != nil {
		go old.Close()
	}
	go a.answerResume(r, from, sig)
}

// answerResume makes the new link for the partner who comes back.
func (a *App) answerResume(r *room, from string, sig Signal) {
	defer func() {
		a.mu.Lock()
		r.answering = false
		a.mu.Unlock()
	}()
	extra := a.settings.Get().ExtraICE
	link, answer, err := newHostLink(extra, sig.SDP, func(l *peerLink) { a.setupLinkHandlers(r, l) })
	if err != nil {
		return
	}
	a.mu.Lock()
	if a.room != r || !r.lost || r.alone {
		a.mu.Unlock()
		link.Close()
		return
	}
	r.pending = link
	r.offer, r.answer = sig.SDP, answer
	if n := cleanName(sig.Name, 20); n != "" {
		r.peerName = n
	}
	r.setPeerChar(sig.Character, sig.Voice)
	m, char, voice, noRevive := r.br.LastMap(), r.myChar, r.myVoice, r.noRevive
	a.status = M("status.peerRejoining", "name", r.peerName)
	a.mu.Unlock()
	log.Println("rejoin: partner is coming back")
	_ = a.nc.SendSignal(from, Signal{Type: "resume-ok", SDP: answer, Map: m, Name: a.settings.Get().PlayerName,
		Character: char, Voice: voice, NoRevive: noRevive, Re: offerTag(sig.SDP)})
}

// onResumeAnswer (joiner): the host's answer to a resume request.
func (a *App) onResumeAnswer(from string, sig Signal) {
	a.mu.Lock()
	r := a.room
	if r == nil || r.isHost || r.hostPK != from || !r.lost || r.pending == nil || r.answered ||
		sig.Re != offerTag(r.pendingOffer) {
		a.mu.Unlock()
		return
	}
	r.answered, r.answeredAt = true, time.Now()
	if sig.Type == "resume-no" {
		a.mu.Unlock()
		clearRejoin()
		a.giveUpRejoin(r, M("err.rejoinRefused"))
		return
	}
	if mapNameRe.MatchString(sig.Map) {
		r.rejoinMap = sig.Map
	}
	if n := cleanName(sig.Name, 20); n != "" {
		r.peerName = n
	}
	r.setPeerChar(sig.Character, sig.Voice)
	r.noRevive = sig.NoRevive
	link := r.pending
	a.mu.Unlock()
	if err := link.AcceptAnswer(sig.SDP); err != nil {
		log.Println("rejoin: bad answer:", err)
	}
}

// handleProbe (host): is a rejoin possible? Only the partner gets an answer.
func (a *App) handleProbe(from string, sig Signal) {
	a.mu.Lock()
	r := a.room
	ended := r != nil && tokenMatch(r.endedToken, sig.Token)
	if r == nil || !r.isHost || r.peerPK != from || (!tokenMatch(r.token, sig.Token) && !ended) || !a.backLimit.allow() {
		a.mu.Unlock()
		return
	}
	state := "no"
	// (their launcher may be back before we notice that the link is gone)
	if !ended && r.started && !r.alone {
		state = "wait"
	}
	a.mu.Unlock()
	go a.nc.SendSignal(from, Signal{Type: "probe-state", Reason: state, Re: sig.Re})
}

// handleResumeBye (host): the partner leaves the session for good.
func (a *App) handleResumeBye(from string, sig Signal) {
	a.mu.Lock()
	r := a.room
	ok := r != nil && r.isHost && r.peerPK == from && tokenMatch(r.token, sig.Token) && r.lost
	a.mu.Unlock()
	if ok {
		log.Println("rejoin: the partner left for good")
		a.PlayAlone()
	}
}

// onProbeState (joiner): the host's answer to our probe.
func (a *App) onProbeState(from string, sig Signal) {
	rec, ok := loadRejoin()
	if !ok || rec.HostPK != from {
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.probeNo == "" || sig.Re != a.probeNo {
		return // not the answer to our last question
	}
	a.probeNo = ""
	if sig.Reason == "wait" {
		a.rejoinSeen = time.Now()
		a.rejoinName, a.rejoinID = cleanName(rec.HostName, 20), rec.HostPK
	} else {
		a.rejoinSeen = time.Time{}
		clearRejoin()
	}
}

// probeLoop asks the host of a saved session whether it still waits for
// us, so "Rejoin" shows only when it can work.
func (a *App) probeLoop() {
	for {
		a.mu.Lock()
		idle := a.mode == "idle"
		if a.room != nil {
			a.noteSession(a.room)
		}
		a.mu.Unlock()
		if rec, ok := loadRejoin(); ok && idle {
			no := newToken()
			a.mu.Lock()
			a.probeNo = no
			a.mu.Unlock()
			_ = a.nc.SendSignal(rec.HostPK, Signal{Type: "probe", Token: rec.Token, Re: no})
		}
		select {
		case <-a.ctx.Done():
			return
		case <-time.After(probeEvery):
		}
	}
}

// Rejoin (joiner, from the main menu): back into the saved session.
func (a *App) Rejoin() error {
	rec, ok := loadRejoin()
	if !ok {
		return E("err.rejoinRefused")
	}
	if a.game.Running() {
		return E("err.gameAlreadyRunning")
	}
	a.mu.Lock()
	if a.mode != "idle" {
		a.mu.Unlock()
		return E("err.alreadyInLobby")
	}
	r := &room{info: LobbyInfo{ID: rec.HostPK, Name: rec.LobbyName, HostName: rec.HostName}, hostPK: rec.HostPK,
		peerPK: rec.HostPK, peerName: cleanName(rec.HostName, 20), myChar: rec.Character, myVoice: cleanVoice(rec.Voice),
		token: rec.Token, started: true, lost: true, rejoin: true, myReady: true, peerReady: true,
		startedAt: time.Unix(rec.Since, 0)}
	if !validCharacter(r.myChar) {
		r.myChar = a.settings.Get().Character
	}
	a.room = r
	a.mode = "joining"
	a.joinNo++
	a.errMsg = nil
	a.rejoinSeen = time.Time{}
	a.status = M("status.rejoining", "name", r.peerName)
	a.mu.Unlock()
	go a.reconnect(r, 45*time.Second)
	return nil
}

// ---------- the joiner's game ended, the launchers still connected ----------

// RelaunchGame (joiner): the game is gone (crashed or closed), the host
// still plays: ask to come back in.
func (a *App) RelaunchGame() error {
	a.mu.Lock()
	r := a.room
	if r == nil || r.isHost || !r.started || r.inGame || !r.connected || r.peer == nil {
		a.mu.Unlock()
		return E("err.rejoinRefused")
	}
	peer := r.peer
	r.askedBack = true
	a.status = M("status.rejoining", "name", r.peerName)
	a.mu.Unlock()
	peer.SendCtl(CtlMsg{Type: "rejoinReq"})
	return nil
}

// rejoinSave: the joiner's last shared save, loaded when coming back.
// rejoinSaveExists: a save of this session (written since the host
// started the game). An older one is from another game: loading it would
// put the joiner somewhere else (the next level change syncs them, a save
// of another story stays wrong). Without one the joiner starts on the
// host's map.
func rejoinSaveExists(since time.Time) bool {
	for _, docs := range documentsDirs() {
		st, err := os.Stat(filepath.Join(docs, "HP2Coop-P2", "Save", "Save0.usa"))
		if err == nil && !since.IsZero() && since.Unix() > 0 && !st.ModTime().Before(since) {
			return true
		}
	}
	return false
}
