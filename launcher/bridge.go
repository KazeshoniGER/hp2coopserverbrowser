package main

import (
	"bytes"
	"net"
	"strconv"
	"sync"
	"time"
)

// modProto is the mod's protocol prefix (CoopManager.PROTO) with the version of
// this launcher and its mod, to be raised together with VERSION; tests check
// that both agree.
const modProto = "HPCOOP|0.1.24"

var (
	// "HPCOOP|<version>|L|...": messages between the game and its own launcher.
	// They are never sent to the partner, and never taken from the partner.
	launcherPrefix = []byte(modProto + "|L|")
	// "HPCOOP|<version>|H|<epoch>|...": the first line of every other packet; the
	// messages follow, one per line (see CoopLink.uc).
	headPrefix  = []byte(modProto + "|H|")
	statePrefix = []byte("S|")
)

// gameBridge carries the local game's UDP packets to the current peer link
// and back. It outlives a link: when the connection to the partner breaks
// and is built again, the game keeps talking to the same local port and its
// co-op session goes on by itself.
type gameBridge struct {
	mu      sync.Mutex
	udp     *net.UDPConn
	dst     *net.UDPAddr // the game's socket
	link    *peerLink
	host    bool
	lastMap string // host: the map the game is on (from its state packets)
	closed  bool
	gone    bool // the partner is gone for good: a game that starts now hears it too
	done    chan struct{}

	onLocal func(cmd string) // a launcher message from the game
}

func portInUse(port int) error { return UIError{M("err.portInUse", "port", strconv.Itoa(port))} }

// gamePortFree reports a port the game needs that another program has. A
// game of ours that is still closing gets a moment. Both addresses: Windows
// may allow 127.0.0.1 although the port is taken on all addresses (the game
// takes it there), and the other way round.
func gamePortFree(host bool) error {
	port := guestGamePort
	if host {
		port = hostGamePort
	}
	free := func(ip net.IP) bool {
		c, err := net.ListenUDP("udp4", &net.UDPAddr{IP: ip, Port: port})
		if err != nil {
			return false
		}
		return c.Close() == nil
	}
	for end := time.Now().Add(3 * time.Second); ; time.Sleep(200 * time.Millisecond) {
		if free(net.IPv4zero) && free(net.IPv4(127, 0, 0, 1)) {
			return nil
		}
		if time.Now().After(end) {
			return portInUse(port)
		}
	}
}

// startHostBridge talks to the host's game: 127.0.0.1:7779 to :7777.
func startHostBridge(onLocal func(string)) (*gameBridge, error) {
	udp, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: hostProxyPort})
	if err != nil {
		return nil, portInUse(hostProxyPort)
	}
	b := &gameBridge{udp: udp, dst: &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: hostGamePort},
		host: true, onLocal: onLocal, done: make(chan struct{})}
	go b.pump()
	go b.keepAddress()
	return b, nil
}

// startClientBridge listens on 127.0.0.1:7780; the joining game connects
// there as if it were the host.
func startClientBridge(onLocal func(string)) (*gameBridge, error) {
	udp, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: clientProxyPort})
	if err != nil {
		return nil, portInUse(clientProxyPort)
	}
	b := &gameBridge{udp: udp, dst: &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: guestGamePort},
		onLocal: onLocal, done: make(chan struct{})}
	go b.pump()
	go b.keepAddress()
	return b, nil
}

// SetLink makes l the link the game's packets go to (nil: dropped).
func (b *gameBridge) SetLink(l *peerLink) {
	b.mu.Lock()
	b.link = l
	if l != nil {
		b.gone = false
	}
	b.mu.Unlock()
	if l != nil {
		l.setBridge(b)
	}
}

func (b *gameBridge) ToGame(p []byte) {
	b.mu.Lock()
	udp, dst, closed := b.udp, b.dst, b.closed
	b.mu.Unlock()
	if !closed && dst != nil {
		_, _ = udp.WriteToUDP(p, dst)
	}
}

// Tell sends a launcher message to the game ("HPCOOP|<version>|L|<cmd>").
func (b *gameBridge) Tell(cmd string) {
	if cmd == "GONE" {
		b.mu.Lock()
		b.gone = true
		b.mu.Unlock()
	}
	b.send(cmd)
}

func (b *gameBridge) send(cmd string) { b.ToGame([]byte(modProto + "|L|" + cmd)) }

func (b *gameBridge) LastMap() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.lastMap
}

func (b *gameBridge) Close() {
	b.mu.Lock()
	if b.closed {
		b.mu.Unlock()
		return
	}
	b.closed = true
	b.link = nil
	close(b.done)
	udp := b.udp
	b.mu.Unlock()
	udp.Close()
}

// keepAddress: the host's game learns our address from the first message it
// hears, so it can reach its launcher even while no partner is connected. A
// game that starts after the partner left for good hears that here too.
func (b *gameBridge) keepAddress() {
	t := time.NewTicker(3 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-b.done:
			return
		case <-t.C:
			b.mu.Lock()
			gone := b.gone
			b.mu.Unlock()
			cmd := "PING"
			if gone {
				cmd = "GONE"
			}
			b.send(cmd)
		}
	}
}

func (b *gameBridge) pump() {
	buf := make([]byte, 65536)
	for {
		n, from, err := b.udp.ReadFromUDP(buf)
		if err != nil {
			return
		}
		if !from.IP.Equal(b.dst.IP) || from.Port != b.dst.Port {
			continue // only the game's own socket
		}
		p := buf[:n]
		if bytes.HasPrefix(p, launcherPrefix) {
			cmd := string(p[len(launcherPrefix):])
			if b.onLocal != nil && len(cmd) <= 80 {
				go b.onLocal(cmd)
			}
			continue
		}
		if b.host {
			b.noteMap(p)
		}
		b.mu.Lock()
		l := b.link
		b.mu.Unlock()
		if l != nil {
			l.sendGame(p)
		}
	}
}

// noteMap remembers the host's map from its state message; a packet holds
// the messages of one frame, one per line.
func (b *gameBridge) noteMap(p []byte) {
	for _, line := range bytes.Split(p, []byte{'\n'}) {
		if !bytes.HasPrefix(line, statePrefix) {
			continue
		}
		m := line[len(statePrefix):]
		if i := bytes.IndexByte(m, '|'); i > 0 && mapNameRe.Match(m[:i]) {
			b.mu.Lock()
			b.lastMap = string(m[:i])
			b.mu.Unlock()
		}
	}
}
