//go:build hostile

package main

import (
	"bytes"
	"fmt"
	"math/rand"
	"os"
	"strings"
	"sync"
)

// A test partner who sends bad packets, to see that the other game neither
// stops nor slows down. Only in test builds (-tags hostile), and only with
// HP2COOP_HOSTILE=1 (broken packets and floods) or 2 (well-formed packets, so
// that the bad messages reach the code that handles them) or 3 (messages with
// real names and places that try to fill the other game with things).
func init() {
	switch os.Getenv("HP2COOP_HOSTILE") {
	case "1":
		hostileCarry = sendHostile
	case "2":
		hostileCarry = (&forger{}).send
	case "3":
		hostileCarry = (&forger{aimed: true}).send
	}
}

// A forger sends messages in the right order and with the right epochs: real
// ones with fields changed, and made-up ones.
type forger struct {
	mu    sync.Mutex
	aimed bool
	foes  map[string][]string // name -> x, y, z
	place []string            // map, x, y, z of the player
	id    int
	epoch string
	calls int
	num   [4]int      // last reliable number per channel
	past  [4][]string // the last reliable lines, sent again and again
	real  []string    // bodies the real game sent
}

// learn remembers names and places from the real game's messages.
func (f *forger) learn(l string) {
	p := strings.Split(l, "|")
	if p[0] == "S" && len(p) > 5 {
		f.place = p[1:5]
	}
	if p[0] == "EN" && len(p) > 5 {
		if f.foes == nil {
			f.foes = map[string][]string{}
		}
		f.foes[p[1]] = p[2:5]
	}
}

// aim makes one message that asks for something new in the other game.
func (f *forger) aim() string {
	f.id++
	at := strings.Join(f.place[1:], "|")
	for name, l := range f.foes { // (a random one)
		switch f.id % 8 {
		case 0:
			return "EO|" + name + "|0"
		case 6:
			return fmt.Sprintf("GA|%s|%d|%s|0|0|100|3", name, rand.Intn(9), strings.Join(l, "|"))
		case 1, 2, 3, 4:
			return fmt.Sprintf("EP|%d|%s|%s|0|0|100|0|0|0|0|1", rand.Intn(7), name, strings.Join(l, "|"))
		case 5:
			return "EN|" + name + "|" + strings.Join(l, "|") + "|0|100000|walk|1|0|1"
		}
		break
	}
	switch rand.Intn(4) {
	case 0:
		return "UNSTUCK|1|" + f.place[0]
	case 1:
		return "SP|HGame.spellFireLarge|" + at + "|0|0|0|1|None|0|0|0"
	case 2:
		return fmt.Sprintf("GP|%d", rand.Intn(f.id))
	}
	return fmt.Sprintf("GB|%d|%d|%s|0|0|100|3", f.id, rand.Intn(9), at)
}

func (f *forger) body() string {
	if f.aimed {
		if f.place == nil {
			return "PING|1"
		}
		return f.aim()
	}
	if len(f.real) == 0 || rand.Intn(3) == 0 {
		return hostileBody()
	}
	parts := strings.Split(f.real[rand.Intn(len(f.real))], "|")
	for n := 1 + rand.Intn(2); n > 0 && len(parts) > 1; n-- {
		i := 1 + rand.Intn(len(parts)-1)
		if rand.Intn(8) == 0 {
			parts = parts[:i]
			continue
		}
		parts[i] = hostileFields[rand.Intn(len(hostileFields))]
	}
	return strings.Join(parts, "|")
}

func (f *forger) send(p []byte, send func([]byte)) {
	f.mu.Lock()
	defer f.mu.Unlock()
	lines := strings.Split(string(p), "\n")
	head := strings.Split(lines[0], "|")
	if len(head) < 5 || head[2] != "H" {
		return
	}
	if head[3] != f.epoch {
		f.epoch, f.num, f.past = head[3], [4]int{}, [4][]string{}
	}
	for _, l := range lines[1:] {
		if r := strings.SplitN(l, "|", 4); r[0] == "R" && len(r) == 4 {
			l = r[3]
		}
		f.learn(l)
		if f.aimed && (strings.HasPrefix(l, "S|") || strings.HasPrefix(l, "HELLO")) {
			send([]byte(lines[0] + "\n" + l)) // still a player to the other game
		}
		if len(f.real) >= 300 {
			f.real = f.real[1:]
		}
		f.real = append(f.real, l)
	}
	f.calls++
	for c := range f.past {
		if f.calls%2 == 0 {
			f.num[c]++
			f.past[c] = append(f.past[c], fmt.Sprintf("R|%d|%d|%s", c, f.num[c], f.body()))
			if len(f.past[c]) > 25 {
				f.past[c] = f.past[c][1:]
			}
		}
		q := lines[0]
		for _, l := range f.past[c] {
			if len(q)+len(l) > 1400 {
				send([]byte(q))
				q = lines[0]
			}
			q += "\n" + l
		}
		if l := f.body(); len(q)+len(l) < 1400 {
			q += "\n" + l // a loose one
		}
		send([]byte(q))
	}
}

var hostileKinds = []string{"S", "HELLO", "HELLOACK", "PING", "PONG", "SP", "PICK", "LTRIG", "MAP", "MV", "EN",
	"ED", "EO", "EP", "GA", "GB", "GP", "GL", "WW", "CUTSTART", "CUTGO", "CUTREADY", "CUTWAIT", "CUTDONE", "CUTBUSY", "CUTNO",
	"CUTWAKE", "SKIP", "SKIPGO", "SKIPALONE", "SPELLS", "SAVEBOOK", "SAVE", "SAFE", "UNSTUCK", "REVIVE", "MSTATE", "MPLAYER",
	"MOP", "MAIM", "MHT", "MRF", "MSP", "MQH", "MQA", "MQS", "MFH", "MFS", "MRESULT", "BYE", "DEATH", "LOADVOTE", "LOADGO", "LOADFORCE", "RJHERE", "RJSAVED",
	"RJRELOADED", "RJOK", "RJALIVE", "CHK", "CHN", "CHG", "L", "", "NOSUCH"}

var hostileFields = []string{"", "0", "-1", "2147483647", "-2147483648", "99999999999999999999", "1e38", "-1e39", "nan", "inf",
	"ADV1WILLOW", "Adv1Willow", "HGame.harry", "HGame.spellFlipendo", "Engine.LevelInfo", "Mover0", "harry0", "CutScene1",
	"exec x", "../../x", "%s%n%d", "a,b,c,d,e,f,g", "1,2,3", "True", "None", "\\x7f", "<b>", strings.Repeat("A", 400)}

func hostileBody() string {
	s := hostileKinds[rand.Intn(len(hostileKinds))]
	for n := rand.Intn(30); n > 0; n-- {
		s += "|" + hostileFields[rand.Intn(len(hostileFields))]
	}
	return s
}

// sendHostile sends, besides each real packet p, some with p's own head (so
// the epochs are right) or a wrong one, and bad messages.
func sendHostile(p []byte, send func([]byte)) {
	head, _, _ := bytes.Cut(p, []byte("\n"))
	n := 4
	if rand.Intn(200) == 0 {
		n = 400 // a flood
	}
	for ; n > 0; n-- {
		q := string(head)
		switch rand.Intn(10) {
		case 0:
			q = fmt.Sprintf("%s|H|%d|%d|%d|%d|1|0|1|0|1|0|%d|X", modProto, rand.Int31(), rand.Int31(), rand.Int31(), rand.Int31(), rand.Int31())
		case 1:
			q = modProto + "|" + hostileBody()
		case 2:
			b := make([]byte, 1+rand.Intn(1400))
			rand.Read(b)
			q = "HPCOOP|" + string(b)
		}
		for k := rand.Intn(40); k > 0 && len(q) < 1300; k-- {
			q += "\n"
			if rand.Intn(2) == 0 {
				q += fmt.Sprintf("R|%d|%d|", rand.Intn(6)-1, rand.Intn(500))
			}
			q += hostileBody()
		}
		send([]byte(q[:min(len(q), 1500)]))
	}
}
