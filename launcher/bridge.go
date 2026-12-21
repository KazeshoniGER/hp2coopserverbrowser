package main

import (
	"bytes"
	"fmt"
	"net"
	"sync"
	"time"
)

// modProto is the mod's protocol prefix (CoopManager.PROTO); a test checks
// that both agree.
const modProto = "HPCOOP|ext3"

var (
	// "HPCOOP|ext3|L|...": messages between the game and its own launcher.
	// They are never sent to the partner, and never taken from the partner.
	launcherPrefix = []byte(modProto + "|L|")
	statePrefix    = []byte(modProto + "|S|")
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

// startHostBridge talks to the host's game on 127.0.0.1:7777.
func startHostBridge(onLocal func(string)) (*gameBridge, error) {
	udp, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		return nil, err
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
		return nil, fmt.Errorf("port %d in use: %w", clientProxyPort, err)
	}
	b := &gameBridge{udp: udp, onLocal: onLocal, done: make(chan struct{})}
	go b.pump()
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

// Tell sends a launcher message to the game ("HPCOOP|ext3|L|<cmd>").
func (b *gameBridge) Tell(cmd string) {
	if cmd == "GONE" {
		b.mu.Lock()
		b.gone = true
		b.mu.Unlock()
	}
	b.ToGame([]byte(modProto + "|L|" + cmd))
}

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

// keepAddress: the host's game answers the last address it heard from. A
// launcher message every few seconds keeps that our socket, so the game can
// reach its launcher even while no partner is connected.
func (b *gameBridge) keepAddress() {
	t := time.NewTicker(3 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-b.done:
			return
		case <-t.C:
			b.Tell("PING")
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
		if !from.IP.IsLoopback() {
			continue
		}
		if b.host {
			if from.Port != hostGamePort {
				continue // only the game's own socket
			}
		} else {
			b.mu.Lock()
			fresh := b.dst == nil || b.dst.Port != from.Port || !b.dst.IP.Equal(from.IP)
			b.dst = from
			gone := b.gone
			b.mu.Unlock()
			if fresh && gone {
				// a game started after the partner left (e.g. a rejoin
				// while the host chose to play alone): tell it too
				b.Tell("GONE")
			}
		}
		p := buf[:n]
		if bytes.HasPrefix(p, launcherPrefix) {
			cmd := string(p[len(launcherPrefix):])
			if b.onLocal != nil && len(cmd) <= 80 {
				go b.onLocal(cmd)
			}
			continue
		}
		if b.host && bytes.HasPrefix(p, statePrefix) {
			m := p[len(statePrefix):]
			if i := bytes.IndexByte(m, '|'); i > 0 && mapNameRe.Match(m[:i]) {
				b.mu.Lock()
				b.lastMap = string(m[:i])
				b.mu.Unlock()
			}
		}
		b.mu.Lock()
		l := b.link
		b.mu.Unlock()
		if l != nil {
			l.sendGame(p)
		}
	}
}
