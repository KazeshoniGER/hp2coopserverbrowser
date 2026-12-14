package main

import (
	"encoding/json"
	"fmt"
	"net"
	"sync"
	"time"

	"github.com/pion/webrtc/v4"
)

// The game's own co-op protocol is plain UDP. Each launcher bridges it to a
// WebRTC data channel, so the games only ever talk to 127.0.0.1 and nobody
// has to open ports or share an IP address.
const (
	hostGamePort    = 7777 // the host's game listens here (mod default)
	clientProxyPort = 7780 // the joining game connects to 127.0.0.1:7780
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

	mu      sync.Mutex
	udp     *net.UDPConn
	gameDst *net.UDPAddr // where packets from the peer are delivered locally
	closed  bool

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
			if l.onState != nil {
				l.onState(true)
			}
		case webrtc.PeerConnectionStateFailed, webrtc.PeerConnectionStateClosed, webrtc.PeerConnectionStateDisconnected:
			if l.onState != nil {
				l.onState(false)
			}
		}
	})
}

func (l *peerLink) attachCtl(dc *webrtc.DataChannel) {
	if dc.Label() != "ctl" || l.ctl != nil {
		return
	}
	l.ctl = dc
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

func (l *peerLink) attachGame(dc *webrtc.DataChannel) {
	if dc.Label() != "game" || l.game != nil {
		return
	}
	l.game = dc
	dc.OnMessage(func(m webrtc.DataChannelMessage) {
		// Only small binary game packets, at a sane rate, reach the game.
		if m.IsString || len(m.Data) == 0 || len(m.Data) > maxGamePacket || !l.gameLimit.allow() {
			return
		}
		l.mu.Lock()
		udp, dst := l.udp, l.gameDst
		l.mu.Unlock()
		if udp != nil && dst != nil {
			_, _ = udp.WriteToUDP(m.Data, dst)
		}
	})
}

func (l *peerLink) ctlOpen() bool {
	return l.ctl != nil && l.ctl.ReadyState() == webrtc.DataChannelStateOpen
}

func (l *peerLink) SendCtl(msg CtlMsg) {
	if l.ctl == nil || l.ctl.ReadyState() != webrtc.DataChannelStateOpen {
		return
	}
	b, _ := json.Marshal(msg)
	_ = l.ctl.SendText(string(b))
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
		return "", fmt.Errorf("keine lokale Verbindungsbeschreibung")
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

// StartHostBridge forwards peer packets to the host's game on 127.0.0.1:7777
// and sends the game's replies back.
func (l *peerLink) StartHostBridge() error {
	udp, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		return err
	}
	l.mu.Lock()
	l.udp = udp
	l.gameDst = &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: hostGamePort}
	l.mu.Unlock()
	go l.pumpFromGame(udp, false)
	return nil
}

// StartClientBridge listens on 127.0.0.1:7780; the joining game connects
// there as if it were the host.
func (l *peerLink) StartClientBridge() error {
	udp, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: clientProxyPort})
	if err != nil {
		return fmt.Errorf("Port %d belegt: %w", clientProxyPort, err)
	}
	l.mu.Lock()
	l.udp = udp
	l.mu.Unlock()
	go l.pumpFromGame(udp, true)
	return nil
}

func (l *peerLink) pumpFromGame(udp *net.UDPConn, learnDst bool) {
	buf := make([]byte, 65536)
	for {
		n, from, err := udp.ReadFromUDP(buf)
		if err != nil {
			return
		}
		if !from.IP.IsLoopback() {
			continue
		}
		if learnDst {
			l.mu.Lock()
			l.gameDst = from
			l.mu.Unlock()
		} else if from.Port != hostGamePort {
			continue // host side: only the game's own socket
		}
		if l.game != nil && l.game.ReadyState() == webrtc.DataChannelStateOpen {
			_ = l.game.Send(append([]byte(nil), buf[:n]...))
		}
	}
}

func (l *peerLink) Close() {
	l.mu.Lock()
	if l.closed {
		l.mu.Unlock()
		return
	}
	l.closed = true
	udp := l.udp
	l.mu.Unlock()
	if udp != nil {
		udp.Close()
	}
	l.pc.Close()
}
