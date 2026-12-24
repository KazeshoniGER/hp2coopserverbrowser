package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"sync"
	"time"

	"github.com/pion/webrtc/v4"
)

// The game's own co-op protocol is plain UDP. Each launcher bridges it to a
// WebRTC data channel, so the games only ever talk to 127.0.0.1 and nobody
// has to open ports or share an IP address.
const (
	// All four are fixed: game and launcher take packets from each other's
	// port only, never from another program on this PC.
	hostGamePort    = 7777 // the host's game (mod default)
	guestGamePort   = 7778 // the joining game (CoopLink.GUEST_PORT)
	hostProxyPort   = 7779 // the host's launcher (CoopLink.LAUNCHER_PORT)
	clientProxyPort = 7780 // the guest's launcher; the joining game connects here
)

var defaultICE = []webrtc.ICEServer{
	{URLs: []string{"stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"}},
	{URLs: []string{"stun:stun.cloudflare.com:3478"}},
}

func iceServers(extra []ICEServer) []webrtc.ICEServer {
	out := append([]webrtc.ICEServer{}, defaultICE...)
	for _, e := range extra {
		out = append(out, webrtc.ICEServer{URLs: e.URLs, Username: e.Username, Credential: e.Credential})
	}
	return out
}

// CtlMsg is sent over the reliable control channel while in the lobby.
type CtlMsg struct {
	Type      string `json:"type"` // hello | character | ready | start | startpoint | revive | leave | chat | kick
	Name      string `json:"name,omitempty"`
	Text      string `json:"text,omitempty"`
	Character string `json:"character,omitempty"`
	Ready     bool   `json:"ready,omitempty"`
}

type peerLink struct {
	pc   *webrtc.PeerConnection
	game *webrtc.DataChannel
	ctl  *webrtc.DataChannel

	mu     sync.Mutex  // for the channels, too
	br     *gameBridge // the local game (set by gameBridge.SetLink)
	up     bool        // the connection is established
	closed bool

	onCtl   func(CtlMsg)
	onState func(connected bool)

	gameLimit rateLimiter
	ctlLimit  rateLimiter
}

const (
	maxGamePacket = 1500 // the mod's packets are far smaller
	maxCtlMsg     = 1024
)

// rateLimiter is a simple token bucket. Zero value = default limits are set
// lazily by allow().
type rateLimiter struct {
	mu     sync.Mutex
	tokens float64
	last   time.Time
	rate   float64 // tokens per second
	burst  float64
}

func (r *rateLimiter) allow() bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	now := time.Now()
	if r.rate == 0 {
		r.rate, r.burst = 400, 800
		r.tokens, r.last = r.burst, now
	}
	r.tokens += now.Sub(r.last).Seconds() * r.rate
	if r.tokens > r.burst {
		r.tokens = r.burst
	}
	r.last = now
	if r.tokens < 1 {
		return false
	}
	r.tokens--
	return true
}

func newLimiter(rate, burst float64) rateLimiter {
	return rateLimiter{rate: rate, burst: burst, tokens: burst, last: time.Now()}
}

func newPeerConnection(extra []ICEServer) (*webrtc.PeerConnection, error) {
	return webrtc.NewPeerConnection(webrtc.Configuration{ICEServers: iceServers(extra)})
}

func (l *peerLink) wire() {
	l.pc.OnConnectionStateChange(func(s webrtc.PeerConnectionState) {
		switch s {
		case webrtc.PeerConnectionStateConnected:
			l.mu.Lock()
			l.up = true
			l.mu.Unlock()
			if l.onState != nil {
				l.onState(true)
			}
		case webrtc.PeerConnectionStateFailed, webrtc.PeerConnectionStateClosed, webrtc.PeerConnectionStateDisconnected:
			l.mu.Lock()
			l.up = false
			l.mu.Unlock()
			if l.onState != nil {
				l.onState(false)
			}
		}
	})
}

func (l *peerLink) attachCtl(dc *webrtc.DataChannel) {
	l.mu.Lock()
	taken := l.ctl != nil
	if dc.Label() == "ctl" && !taken {
		l.ctl = dc
	}
	l.mu.Unlock()
	if dc.Label() != "ctl" || taken {
		return
	}
	dc.OnMessage(func(m webrtc.DataChannelMessage) {
		if len(m.Data) > maxCtlMsg || !l.ctlLimit.allow() {
			return
		}
		var msg CtlMsg
		if json.Unmarshal(m.Data, &msg) == nil && l.onCtl != nil {
			l.onCtl(msg)
		}
	})
}

// gamePacketOK: a partner's packet starts like one from game to game (so
// never like a launcher message) and has no zero byte, which would end the
// text early in the game. Another version's first line passes too: the game
// then says that the versions differ.
func gamePacketOK(p []byte) bool {
	if bytes.IndexByte(p, 0) >= 0 {
		return false
	}
	if bytes.HasPrefix(p, []byte(modProto)) {
		return bytes.HasPrefix(p, headPrefix)
	}
	return bytes.HasPrefix(p, []byte("HPCOOP|"))
}

func (l *peerLink) attachGame(dc *webrtc.DataChannel) {
	l.mu.Lock()
	taken := l.game != nil
	if dc.Label() == "game" && !taken {
		l.game = dc
	}
	l.mu.Unlock()
	if dc.Label() != "game" || taken {
		return
	}
	dc.OnMessage(func(m webrtc.DataChannelMessage) {
		// Only small binary game packets, at a sane rate, reach the game.
		if m.IsString || len(m.Data) == 0 || len(m.Data) > maxGamePacket || !l.gameLimit.allow() {
			return
		}
		if !gamePacketOK(m.Data) {
			return
		}
		l.mu.Lock()
		br := l.br
		l.mu.Unlock()
		if br != nil {
			br.ToGame(m.Data)
		}
	})
}

func (l *peerLink) channels() (ctl, game *webrtc.DataChannel) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.ctl, l.game
}

func (l *peerLink) hasCtl() bool {
	ctl, _ := l.channels()
	return ctl != nil
}

func (l *peerLink) ctlOpen() bool {
	ctl, _ := l.channels()
	return ctl != nil && ctl.ReadyState() == webrtc.DataChannelStateOpen
}

func (l *peerLink) SendCtl(msg CtlMsg) {
	if l == nil || !l.ctlOpen() {
		return
	}
	b, _ := json.Marshal(msg)
	ctl, _ := l.channels()
	_ = ctl.SendText(string(b))
}

// waitGathering returns the local description once all ICE candidates are
// collected, so the whole handshake fits into one message each way.
func waitGathering(pc *webrtc.PeerConnection) (string, error) {
	done := webrtc.GatheringCompletePromise(pc)
	select {
	case <-done:
	case <-time.After(10 * time.Second):
	}
	d := pc.LocalDescription()
	if d == nil {
		return "", fmt.Errorf("no local connection description")
	}
	return d.SDP, nil
}

// newJoinerLink creates the joining side and returns the offer SDP.
func newJoinerLink(extra []ICEServer) (*peerLink, string, error) {
	pc, err := newPeerConnection(extra)
	if err != nil {
		return nil, "", err
	}
	l := &peerLink{pc: pc, ctlLimit: newLimiter(10, 30)}
	l.wire()
	ordered := false
	var noRetransmit uint16 = 0
	game, err := pc.CreateDataChannel("game", &webrtc.DataChannelInit{Ordered: &ordered, MaxRetransmits: &noRetransmit})
	if err != nil {
		pc.Close()
		return nil, "", err
	}
	ctl, err := pc.CreateDataChannel("ctl", nil)
	if err != nil {
		pc.Close()
		return nil, "", err
	}
	l.attachGame(game)
	l.attachCtl(ctl)
	offer, err := pc.CreateOffer(nil)
	if err != nil {
		pc.Close()
		return nil, "", err
	}
	if err := pc.SetLocalDescription(offer); err != nil {
		pc.Close()
		return nil, "", err
	}
	sdp, err := waitGathering(pc)
	if err != nil {
		pc.Close()
		return nil, "", err
	}
	return l, sdp, nil
}

func (l *peerLink) AcceptAnswer(sdp string) error {
	return l.pc.SetRemoteDescription(webrtc.SessionDescription{Type: webrtc.SDPTypeAnswer, SDP: sdp})
}

// newHostLink answers a join offer and returns the answer SDP.
func newHostLink(extra []ICEServer, offer string, setup func(*peerLink)) (*peerLink, string, error) {
	pc, err := newPeerConnection(extra)
	if err != nil {
		return nil, "", err
	}
	l := &peerLink{pc: pc, ctlLimit: newLimiter(10, 30)}
	if setup != nil {
		setup(l)
	}
	l.wire()
	pc.OnDataChannel(func(dc *webrtc.DataChannel) {
		switch dc.Label() {
		case "game":
			l.attachGame(dc)
		case "ctl":
			l.attachCtl(dc)
			dc.OnOpen(func() {
				if l.onState != nil {
					l.onState(true)
				}
			})
		}
	})
	if err := pc.SetRemoteDescription(webrtc.SessionDescription{Type: webrtc.SDPTypeOffer, SDP: offer}); err != nil {
		pc.Close()
		return nil, "", err
	}
	answer, err := pc.CreateAnswer(nil)
	if err != nil {
		pc.Close()
		return nil, "", err
	}
	if err := pc.SetLocalDescription(answer); err != nil {
		pc.Close()
		return nil, "", err
	}
	sdp, err := waitGathering(pc)
	if err != nil {
		pc.Close()
		return nil, "", err
	}
	return l, sdp, nil
}

func (l *peerLink) setBridge(b *gameBridge) {
	l.mu.Lock()
	l.br = b
	l.mu.Unlock()
}

// Up: the connection is established right now.
func (l *peerLink) Up() bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.up && !l.closed
}

func (l *peerLink) sendGame(p []byte) {
	_, game := l.channels()
	if game != nil && game.ReadyState() == webrtc.DataChannelStateOpen {
		testFault.carry(append([]byte(nil), p...), func(b []byte) { _ = game.Send(b) })
	}
}

func (l *peerLink) Close() {
	l.mu.Lock()
	if l.closed {
		l.mu.Unlock()
		return
	}
	l.closed = true
	l.br = nil
	l.mu.Unlock()
	l.pc.Close()
}
