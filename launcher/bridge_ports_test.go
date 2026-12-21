package main

import (
	"net"
	"os"
	"regexp"
	"strconv"
	"testing"
	"time"
)

// The mod and the launcher must agree on the fixed ports.
func TestPortsMatchMod(t *testing.T) {
	b, err := os.ReadFile("modsrc/HGame/CoopLink.uc")
	if err != nil {
		t.Fatal(err)
	}
	for name, want := range map[string]int{"GUEST_PORT": guestGamePort, "LAUNCHER_PORT": hostProxyPort} {
		m := regexp.MustCompile(`const ` + name + ` = (\d+);`).FindSubmatch(b)
		if m == nil || string(m[1]) != strconv.Itoa(want) {
			t.Errorf("CoopLink.%s is not %d", name, want)
		}
	}
}

// Another local program must not take the place of the joining game.
func TestGuestBridgeTakesOnlyTheGame(t *testing.T) {
	got := make(chan string, 8)
	b, err := startClientBridge(func(cmd string) { got <- cmd })
	if err != nil {
		t.Skip("port in use: ", err)
	}
	defer b.Close()
	dst := &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: clientProxyPort}
	send := func(port int, cmd string) {
		c, err := net.DialUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: port}, dst)
		if err != nil {
			t.Skip("port in use: ", err)
		}
		defer c.Close()
		if _, err := c.Write([]byte(modProto + "|L|" + cmd)); err != nil {
			t.Fatal(err)
		}
	}
	send(0, "STRANGER")
	send(guestGamePort, "GAME")
	select {
	case cmd := <-got:
		if cmd != "GAME" {
			t.Fatalf("took %q", cmd)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("the game was not heard")
	}
}

func TestTunnelPacketShape(t *testing.T) {
	for in, want := range map[string]bool{
		modProto + "|H|1|2|1|0\nS|x":         true,
		modProto + "|L|GONE":                 false,
		modProto + "|":                       false,
		"0123456789abL|GONE":                 false,
		modProto + "|H|1|2|1|0\nS|x\x00junk": false,
	} {
		if got := gamePacketOK([]byte(in)); got != want {
			t.Errorf("%q: %v", in, got)
		}
	}
}

func TestNetFault(t *testing.T) {
	for _, s := range []string{"", "1,2", "a,b,c", "-1,0,0", "0,0,101"} {
		if _, err := parseNetFault(s); err == nil {
			t.Errorf("%q taken", s)
		}
	}
	f, err := parseNetFault("0,0,100")
	if err != nil {
		t.Fatal(err)
	}
	f.carry(nil, func([]byte) { t.Error("sent despite full loss") })
	sent := false
	(*netFault)(nil).carry(nil, func([]byte) { sent = true })
	if !sent {
		t.Error("not sent without a fault")
	}
}
