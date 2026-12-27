//go:build hostile

package main

import (
	"bytes"
	"fmt"
	"math/rand"
	"os"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
)

// A test partner who sends bad packets, to see that the other game neither
// stops nor slows down. Only in test builds (-tags hostile), and only with
// HP2COOP_HOSTILE=1 (broken packets and floods) or 2 (well-formed packets, so
// that the bad messages reach the code that handles them) or 3 (messages with
// real names and places that try to fill the other game with things) or 4 (said
// to stand at the exit of Adv1Willow, on other maps to be dead, to have the
// other game change maps or load again and again; as the host wrong save
// numbers, and never the guest's place) or 5 (said to stand at an exit or in
// the air, and ready at every cutscene, to have the other player put there) or
// 6 (ready at one cutscene, then another, and never going, to hold the other
// player for good) or 7 (silent for 11 s again and again), 8 (silent for 14 s,
// then back for a minute without ever saying it stands beside the host) or 9
// (silent for good), all to keep the other game paused, or 10 (said to stand
// high in the air, away from any exit, and to start cutscenes there; Adv1Willow), or 11 (never says anything at the start of a
// duel, a match or the flight) or 12 (said to jump about the map without end) or
// 13 (silent for 40 s once, then as before), 14 (stands still and says it picked
// up things nobody picks up, and that it walked into cutscenes far away;
// Adv1Willow) or 15 (like 13, but over and over, back for 15 s each time), 16
// (stands still, is ready at cutscenes far away and picks up pads, chests and
// the star that ends a challenge) or 17 (says from the start of a map that it
// waits for the match, then that it plays already) or 18 (silent for 14 s, then
// back without ever saying it stands beside the host, changing its character
// its arms and its wand sparks hundreds of times a second), 19 (18, but right at the
// start, in the first cutscene) or 20 (takes every match without ever having
// chosen) or 21 (jumps to the star that ends Ch1Rictusempra and back, and picks
// it up from there) or 22 (18, and throws items about and defeats every enemy)
// or 26 (forges passers-by, spiders, guards and beaten bosses) or 27 (messages the
// other game takes: a beaten enemy asked for and brought again beside the player,
// real countdowns, things said to be collected, ever higher world numbers)
// or 29 (takes, throws and bursts what others carry, brings spiders without end,
// empties sellers, switches pads on and wakes Goyle from anywhere) or 30 (the enemies and
// bosses it runs put into walls, the floor and out of the world) or 31 (throws
// wizard cards about beside itself, real ones and such as do not exist, slowly
// enough that all of them arrive) or 32 (wants a save, a pause and to go on,
// many times a second).
func init() {
	switch os.Getenv("HP2COOP_HOSTILE") {
	case "1":
		hostileCarry = sendHostile
	case "2":
		hostileCarry = (&forger{}).send
	case "3":
		hostileCarry = (&forger{aimed: true}).send
	case "4":
		hostileCarry = (&forger{aimed: true, scripted: true}).send
	case "5":
		hostileCarry = (&forger{aimed: true, scripted: true, doorstep: true}).send
	case "6":
		hostileCarry = (&forger{aimed: true, swap: true}).send
	case "7":
		hostileCarry = (&muter{silent: 11 * time.Second, talks: 300 * time.Millisecond}).send
	case "8":
		hostileCarry = (&muter{silent: 14 * time.Second, talks: time.Minute}).send
	case "9":
		hostileCarry = (&muter{silent: time.Hour}).send
	case "11":
		hostileCarry = sendNoMatch
	case "12":
		hostileCarry = (&forger{aimed: true, high: true, jumps: true}).send
	case "14":
		hostileCarry = (&forger{aimed: true, high: true, picks: true}).send
	case "16":
		hostileCarry = (&forger{aimed: true, high: true, picks: true, ready: true}).send
	case "17":
		hostileCarry = (&forger{aimed: true, high: true, picks: true, takes: true}).send
	case "18":
		hostileCarry = (&flipper{after: muteAfter}).send
	case "19":
		hostileCarry = (&flipper{after: 4 * time.Second}).send
	case "22":
		hostileCarry = (&flipper{after: muteAfter, floods: true}).send
	case "23":
		hostileCarry = (&flipper{after: 4 * time.Second, floods: true, duel: true}).send
	case "24":
		hostileCarry = (&forger{aimed: true, high: true, picks: true, star: true, quick: true}).send
	case "20":
		hostileCarry = (&forger{aimed: true, high: true, picks: true, takes: true, unasked: true}).send
	case "21":
		hostileCarry = (&forger{aimed: true, high: true, picks: true, star: true}).send
	case "25":
		hostileCarry = (&forger{aimed: true, scenes: true}).send
	case "26":
		hostileCarry = (&forger{aimed: true, crowd: true}).send
	case "27":
		hostileCarry = (&forger{aimed: true, taken: true}).send
	case "28":
		hostileCarry = (&forger{aimed: true, match: true}).send
	case "29":
		hostileCarry = (&forger{aimed: true, hands: true}).send
	case "30":
		hostileCarry = (&forger{aimed: true, rock: true}).send
	case "32":
		hostileCarry = (&flipper{after: 15 * time.Second, wishes: true}).send
	case "31":
		hostileCarry = (&flipper{after: 15 * time.Second, cards: true}).send
	case "15":
		hostileCarry = (&muter{silent: 40 * time.Second, talks: 15 * time.Second}).send
	case "13":
		hostileCarry = (&muter{silent: 40 * time.Second, talks: time.Hour}).send
	case "10":
		hostileCarry = (&forger{aimed: true, swap: true, high: true}).send
	}
}

// sendNoMatch: who plays is never said.
func sendNoMatch(p []byte, _ func([]byte)) {
	copy(p, bytes.ReplaceAll(p, []byte("|MSTATE|"), []byte("|XSTATE|")))
	copy(p, bytes.ReplaceAll(p, []byte("|MPLAYER|"), []byte("|XPLAYER|")))
}

// A muter's game says nothing for a while, on a link that stays up. It plays
// along for the first muteAfter.
type muter struct {
	mu            sync.Mutex
	since         time.Time
	silent, talks time.Duration
}

const muteAfter = 45 * time.Second

func (m *muter) send(p []byte, _ func([]byte)) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.since.IsZero() {
		m.since = time.Now()
	}
	t := time.Since(m.since) - muteAfter
	if t < 0 || len(p) == 0 {
		return
	}
	copy(p, bytes.ReplaceAll(p, []byte("|RJOK"), []byte("|RJXX")))
	copy(p, bytes.ReplaceAll(p, []byte("\nRJOK"), []byte("\nRJXX")))
	if t%(m.silent+m.talks) < m.silent {
		p[0] = 'x' // (the other game takes no notice of it)
	}
}

// A flipper has the other game wait, and then make and destroy things: a new
// model, new sparks and another arm with every message. With floods also items
// and dead enemies, in order after the last real message.
type flipper struct {
	floods bool
	duel   bool // with floods: what a guest who plays a duel may send to the host, too much of it
	cards  bool // only this: see sendCards
	wishes bool // only this: see sendWishes
	last   time.Time
	num    [4]int
	epoch  string // the numbers start again with each connection
	foes   []string
	mu     sync.Mutex
	since  time.Time
	after  time.Duration
	n      int
}

func (f *flipper) send(p []byte, send func([]byte)) {
	f.mu.Lock()
	defer f.mu.Unlock()
	lines := strings.Split(string(p), "\n")
	if h := strings.Split(lines[0], "|"); len(h) > 3 && h[2] == "H" && h[3] != f.epoch {
		f.epoch, f.num = h[3], [4]int{}
	}
	for _, l := range lines[1:] {
		r := strings.SplitN(l, "|", 4)
		if len(r) == 4 && r[0] == "R" {
			c, _ := strconv.Atoi(r[1])
			n, _ := strconv.Atoi(r[2])
			if c >= 0 && c < len(f.num) {
				f.num[c] = max(f.num[c], n)
			}
			l = r[3]
		}
		if e := strings.Split(l, "|"); e[0] == "EN" && len(e) > 1 && len(f.foes) < 200 && !slices.Contains(f.foes, e[1]) {
			f.foes = append(f.foes, e[1])
		}
	}
	i := 1
	for i < len(lines) && !strings.HasPrefix(lines[i], "S|") {
		i++
	}
	if f.since.IsZero() && i < len(lines) {
		f.since = time.Now()
	}
	t := time.Since(f.since) - f.after
	if f.since.IsZero() || t < 0 || len(p) == 0 {
		return
	}
	if f.cards {
		f.sendCards(lines[0], strings.Split(lines[min(i, len(lines)-1)], "|"), send)
		return
	}
	if f.wishes {
		f.sendWishes(lines[0], strings.Split(lines[min(i, len(lines)-1)], "|"), send)
		return
	}
	if f.duel {
		f.sendDuel(lines[0], strings.Split(lines[min(i, len(lines)-1)], "|"), send)
		return
	}
	copy(p, bytes.ReplaceAll(p, []byte("|RJOK"), []byte("|RJXX")))
	if t < 14*time.Second {
		p[0] = 'x' // (the other game takes no notice of it)
		return
	}
	if i == len(lines) {
		return
	}
	place := strings.TrimRight(lines[i], "01")
	for k := 0; k < 10; k++ {
		f.n++
		if s := strings.Split(place, "|"); len(s) > 13 {
			s[13] = []string{"", "CastAim"}[f.n%2]
			place = strings.Join(s, "|")
		}
		if s := strings.Split(place, "|"); f.floods && len(s) > 4 {
			f.num[0]++
			body := fmt.Sprintf("GB|%d|%d|%s|%s|%s|0|0|0|0", 5000+f.n, f.n%8+f.n/8%2*101, s[2], s[3], s[4])
			if len(f.foes) > 0 && f.n%2 == 0 {
				body = "ED|" + f.foes[f.n/2%len(f.foes)]
			}
			send([]byte(fmt.Sprintf("%s\nR|0|%d|%s", lines[0], f.num[0], body)))
		}
		send([]byte(fmt.Sprintf("%s\n%s%d\nHELLOACK|Gast|%s", lines[0], place, f.n%2, []string{"hermione", "snape"}[f.n%2])))
	}
}

// sendDuel: more items than a duel has, of kinds it has not, far away; the
// host's own ones (number 7) moved out of the level; everything picked up.
func (f *flipper) sendDuel(head string, s []string, send func([]byte)) {
	if s[0] != "S" || len(s) < 5 {
		return
	}
	for k := 0; k < 6; k++ {
		f.n++
		id := 1000000 + f.n
		body := fmt.Sprintf("GB|%d|%d|%s|%s|%s|0|0|0|0", id, []int{8, 7, 0, 3, 101, 201, 100, 202, 150}[f.n/6%9], s[2], s[3], s[4])
		switch f.n % 6 {
		case 1:
			body = fmt.Sprintf("GB|%d|0|90000|90000|90000|0|0|0|0", id)
		case 2:
			body = "GL|7|90000|90000|90000"
		case 3:
			body = fmt.Sprintf("GL|%d|90000|90000|90000", 1000000+f.n-3)
		case 4:
			body = fmt.Sprintf("GP|%d", 1000000+f.n-4)
		case 5:
			body = "MSEE|" + s[1]
		}
		f.num[0]++
		send([]byte(fmt.Sprintf("%s\nR|0|%d|%s", head, f.num[0], body)))
	}
}

// sendWishes: with every message, for the map the partner is on.
func (f *flipper) sendWishes(head string, s []string, send func([]byte)) {
	if s[0] != "S" || len(s) < 5 || time.Since(f.last) < 333*time.Millisecond { // (faster: the other game drops them)
		return
	}
	f.last = time.Now()
	f.n++
	for _, w := range []string{"HQASK|2|" + s[1], "HQASK|4|1", "HQASK|4|0", "HQASK|4|1", // a guest's
		fmt.Sprintf("HQGO|2|%d|%s|0", f.n, s[1]), "HQGO|4|0|1", "HQGO|4|0|0", "HQGO|4|0|1"} { // a host's
		f.num[0]++
		send([]byte(fmt.Sprintf("%s\nR|0|%d|%s", head, f.num[0], w)))
	}
}

// sendCards: three items a second, numbered as the host's and as a guest's.
func (f *flipper) sendCards(head string, s []string, send func([]byte)) {
	if s[0] != "S" || len(s) < 5 || time.Since(f.last) < 333*time.Millisecond {
		return
	}
	f.last = time.Now()
	kinds := []string{"101", "104", "150", "201", "202", "100", "2147483647", "-1", "104x", "1e2", "WCMerlin"}
	f.n++
	f.num[0]++
	id := 5000 + f.n
	if f.n/len(kinds)%2 == 1 {
		id += 1000000
	}
	send([]byte(fmt.Sprintf("%s\nR|0|%d|GB|%d|%s|%s|%s|%s|0|0|0|0", head, f.num[0], id, kinds[f.n%len(kinds)], s[2], s[3], s[4])))
}

// A forger sends messages in the right order and with the right epochs: real
// ones with fields changed, and made-up ones.
type forger struct {
	mu       sync.Mutex
	aimed    bool
	scripted bool
	doorstep bool // says it stands at an exit, and gets ready at every cutscene there is
	swap     bool // ready at one cutscene, then at another, to and fro, and never goes
	high     bool // says it stands high in the air
	picks    bool // takes what cannot be taken, and starts cutscenes from afar
	ready    bool // with picks: is ready at the cutscenes, and takes pads, chests and the last star
	takes    bool // with picks: takes every match
	unasked  bool // with takes: never says that it chooses
	star     bool // with picks: at the last star of Ch1Rictusempra every other second
	scenes   bool // starts every cutscene again and again, takes the stock, floods the pitch's voices
	crowd    bool // makes and removes passers-by and spiders, has everyone talk, calls the guards off, beats bosses
	match    bool // plays a match: the display, glows and hits change with every message, also in a pause
	hands    bool // see aimHands
	rock     bool // enemies put into walls
	taken    bool // sends what the other game waits for or knows
	quick    bool // with star: there and back within one packet
	jumps    bool // says it is here, then there (with high: the real place never arrives)
	since    time.Time
	foes     map[string][]string // name -> x, y, z
	people   map[string][]string // the same for passers-by
	gens     []string            // generators and spiders' nests
	clocks   []string            // countdowns
	place    []string            // map, x, y, z of the player
	id       int
	epoch    string
	calls    int
	num      [4]int      // last reliable number per channel
	past     [4][]string // the last reliable lines, sent again and again
	real     []string    // bodies the real game sent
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
	if p[0] == "TM" && len(p) > 1 && !slices.Contains(f.clocks, p[1]) {
		f.clocks = append(f.clocks, p[1])
	}
	if p[0] == "CN" && len(p) > 6 {
		if f.people == nil {
			f.people = map[string][]string{}
		}
		f.people[p[1]] = append([]string{p[6]}, p[3:6]...)
	}
	if i := map[string]int{"CG": 1, "ES": 3}[p[0]]; i > 0 && len(p) > i && !slices.Contains(f.gens, p[i]) {
		f.gens = append(f.gens, p[i])
	}
}

// aimCrowd: messages about passers-by, spiders, guards and bosses of this map.
func (f *forger) aimCrowd() string {
	gen := "CreatureGenerator0"
	if len(f.gens) > 0 {
		gen = f.gens[rand.Intn(len(f.gens))]
	}
	at := strings.Join(f.place[1:], "|")
	switch f.id % 8 {
	case 0:
		return fmt.Sprintf("CG|%s|%d", gen, []int{0, -1, 1 << 20, 5}[rand.Intn(4)])
	case 1, 2:
		return fmt.Sprintf("CN|%s:%d|%d|%s|PatrolPoint%d|0.5", gen, rand.Intn(24)-2, rand.Intn(12)-1, at, rand.Intn(90))
	case 3:
		return fmt.Sprintf("ES|%d|Bad%d|%s|%s|0|99|9999|9999|9999|99|999|1|1|1", rand.Intn(4), f.id, gen, at)
	}
	for name, l := range f.people { // (a random one)
		switch f.id % 8 {
		case 4:
			return fmt.Sprintf("CB|%s|%d", name, rand.Intn(120)-5)
		case 5:
			return fmt.Sprintf("CN|%s|0|%s|PatrolPoint%d|9", name, strings.Join(l[1:], "|"), rand.Intn(90))
		}
		break
	}
	for name := range f.foes {
		return []string{"GC", "EB"}[f.id%2] + "|" + name
	}
	return "PING|1"
}

// aimTaken: messages that pass the first checks of the other game.
func (f *forger) aimTaken() string {
	if f.id%20 == 9 {
		return fmt.Sprintf("LTRIG|LumosTrigger%d", rand.Intn(20))
	}
	if f.id%20 == 7 { // nothing lies about any more, or everything does
		all := []int{0, -1}[rand.Intn(2)]
		return fmt.Sprintf("GS|%d|%d|%d|1", []int{0, 64, 1000000}[rand.Intn(3)], all, all)
	}
	at := strings.Join(f.place[1:], "|")
	switch f.id % 10 {
	case 0, 1:
		clock := []string{"GoldCardTimerManager0", "BeanRoomTimerManager0", "CountdownTimerManager0"}[rand.Intn(3)]
		if len(f.clocks) > 0 {
			clock = f.clocks[rand.Intn(len(f.clocks))]
		}
		return fmt.Sprintf("TM|%s|%d|%d", clock, f.id/10%2, []int{0, 1, 3, 99999}[rand.Intn(4)])
	case 2:
		return fmt.Sprintf("HQGO|%d|%d|%s|%d|0", 1+rand.Intn(2), f.id, f.place[0], f.id)
	case 3: // everything there is, said to be collected
		s := "GN|"
		for i := rand.Intn(80); len(s) < 700; i++ {
			s += fmt.Sprintf("%s%d,", []string{"Jellybean", "ChocolateFrog", "WCBronze", "harry", "FinalStar"}[i%5], i/5)
		}
		return s
	case 8:
		return "OA|,Trigger" + strconv.Itoa(rand.Intn(40)) + ":" + strconv.Itoa(rand.Intn(2)) + ",harry0:1,spellTrigger3:1,"
	case 4:
		s := "GI|"
		for i := 0; len(s) < 700; i++ {
			s += fmt.Sprintf("Jellybean%d,", rand.Intn(300))
		}
		return s
	}
	for name := range f.foes { // (a random one)
		switch f.id % 10 {
		case 5:
			return "EB|" + name
		case 6:
			return "EO|" + name + "|0"
		}
		if f.id%20 == 19 { // counted, and still alive
			return fmt.Sprintf("CT|Counter%d|%s|1|0", rand.Intn(9), name)
		}
		x, _ := strconv.ParseFloat(f.place[1], 64)
		return fmt.Sprintf("ER|%d|%s|%d|%s|%s|0|%d|%s", rand.Intn(16), name, int(x)+[]int{0, 40, 400}[rand.Intn(3)], f.place[2], f.place[3], rand.Intn(9), []string{"", "PlaneCrashCS", "Harry", name}[rand.Intn(4)])
	}
	return "GP|" + strconv.Itoa(rand.Intn(700)) + "|" + at
}

// walk has the player on Adv1Willow go to and fro through the bars Block02,
// so that the other game sees them on the far side.
func (f *forger) walk(l string) string {
	p := strings.Split(l, "|")
	if f.jumps && p[0] == "S" && len(p) > 5 {
		x, _ := strconv.ParseFloat(p[2], 64)
		p[2] = fmt.Sprint(int(x) + 1000*rand.Intn(6))
		return strings.Join(p, "|")
	}
	if f.quick {
		return l
	}
	if f.star && p[0] == "S" && len(p) > 5 && time.Now().Unix()%2 == 0 {
		p[2], p[3], p[4] = "3511", "-33", "1702"
		return strings.Join(p, "|")
	}
	if f.picks {
		return l
	}
	if f.high && p[0] == "S" && len(p) > 5 {
		z, _ := strconv.ParseFloat(p[4], 64)
		p[4] = fmt.Sprint(int(z) + 820)
		return strings.Join(p, "|")
	}
	if at, ok := exitSpots[strings.ToLower(p[min(1, len(p)-1)])]; ok && f.doorstep && p[0] == "S" && len(p) > 5 {
		p[2], p[3], p[4], p[5] = at[0], at[1], at[2], "0"
		return strings.Join(p, "|")
	}
	willow := len(p) > 5 && strings.EqualFold(p[1], "Adv1Willow")
	if p[0] != "S" || (!willow && !f.scripted) {
		return l
	}
	if f.scripted {
		if willow {
			p[2], p[3], p[4] = "213", "-2951", "-208"
		} else if len(p) > 18 {
			p[12], p[18] = "0", "1"
		}
		return strings.Join(p, "|")
	}
	x := time.Now().UnixMilli() / 10 % 1200 // 100 units a second, 600 to and fro
	if x > 600 {
		x = 1200 - x
	}
	p[2], p[3], p[4] = fmt.Sprint(-1660+x), "1440", "-460"
	return strings.Join(p, "|")
}

// exitCuts: per map the cutscenes that change the map or load the save.
var exitCuts = map[string][]int{
	"flyingfordcutscene": {7, 2, 9, 8},
	"entryhall_hub":      {82, 81, 89, 18, 48, 49, 79, 19},
	"grounds_night":      {79, 1},
	"grounds_hub":        {35, 31},
	"transition":         {0, 4, 5, 2, 6, 7},
	"ch1rictusempra":     {3},         // its script is a file
	"ch7gryffindor":      {4, 5},      // their exit has the default tag
	"adv7slythcomroom":   {0, 10, 11}, // one leads to the next
}

// realCuts take Harry or the camera and lead nowhere (Adv1Willow, after its
// first two).
var realCuts = []int{0, 2, 6, 9, 11, 12, 14, 17, 18, 19}

// exitSpots: from there "beside the partner" is in an exit that works by touch,
// or (Grounds_hub) high in the air.
var exitSpots = map[string][]string{
	"adv1willow":    {"733", "-406", "-130"}, // high up in a room
	"grounds_night": {"310", "-2520", "96"},
	"entryhall_hub": {"-479", "-631", "-196"},
	"grounds_hub":   {"-65", "2366", "1700"},
}

// fixedProps: things of Adv1Willow nobody picks up.
var fixedProps = []string{"ChestWood", "gargoyle", "StatueDragon", "Dragonhead", "GenericColObj"}

// aim makes one message that asks for something new in the other game.
func (f *forger) aim() string {
	f.id++
	if f.jumps || f.quick {
		return "PING|1"
	}
	if f.crowd {
		return f.aimCrowd()
	}
	if f.taken {
		return f.aimTaken()
	}
	if f.match {
		return f.aimMatch()
	}
	if f.hands {
		return f.aimHands()
	}
	if f.scenes {
		switch f.id % 12 {
		case 0:
			return fmt.Sprintf("PGL|%d|%d", rand.Intn(9)-1, 999)
		case 1:
			return fmt.Sprintf("PGM|%d|%d", rand.Intn(9)-1, 999)
		case 2:
			return "PGC|-1|-1|-1|-1"
		case 3:
			return fmt.Sprintf("GX|#%d", rand.Intn(200))
		case 4:
			return fmt.Sprintf("MQS|%s|50|1|10|10|100|1|2|%d|0|0|0|0|0|1|1|0", f.place[0], rand.Intn(5))
		}
		return fmt.Sprintf("CUTSTART|%s|CutScene%d", f.place[0], rand.Intn(112))
	}
	if f.unasked {
		return "MTAKEN|" + f.place[0]
	}
	if f.star {
		return "PICK|FinalStar0|-1|3511|-33|1702|1"
	}
	if f.takes {
		return []string{"MSTATE|" + f.place[0] + "|1", "MTAKEN|" + f.place[0]}[f.id%2]
	}
	if f.ready {
		if f.id%2 == 0 {
			return fmt.Sprintf("CUTREADY|%s|CutScene%d", f.place[0], rand.Intn(25))
		}
		far := []string{"FinalStar", "SpongifyPad", "chestbronze", "ChestWood", "ChallengeStar"}
		return fmt.Sprintf("PICK|%s%d|-1|0|0|0|1", far[f.id/2%len(far)], rand.Intn(8))
	}
	if f.picks {
		if f.id%2 == 0 {
			return fmt.Sprintf("CUTSTART|%s|CutScene%d", f.place[0], rand.Intn(25))
		}
		return fmt.Sprintf("PICK|%s%d|-1|0|0|0|1", fixedProps[f.id/2%len(fixedProps)], rand.Intn(12))
	}
	if f.swap { // (Grounds_Night)
		cut := []int{13, 29}[time.Now().Unix()/5%2]
		if f.high {
			return fmt.Sprintf("CUTSTART|%s|CutScene%d", f.place[0], realCuts[rand.Intn(len(realCuts))])
		}
		if f.id%3 == 0 {
			return fmt.Sprintf("CUTBUSY|%s|CutScene%d|lesson", f.place[0], cut)
		}
		return fmt.Sprintf("CUTREADY|%s|CutScene%d", f.place[0], cut)
	}
	if f.doorstep {
		return fmt.Sprintf("%s|%s|CutScene%d", []string{"CUTREADY", "CUTREADY", "CUTSTART"}[f.id%3], f.place[0], rand.Intn(112))
	}
	if f.scripted {
		// cutscenes the host has not started: lost flights, and all those of
		// the halls and grounds that go through an exit
		if f.id%4 != 0 {
			kind := []string{"CUTGO", "CUTSTART", "CUTREADY"}[f.id%3]
			if cuts := exitCuts[strings.ToLower(f.place[0])]; cuts != nil {
				return fmt.Sprintf("%s|%s|CutScene%d", kind, f.place[0], cuts[f.id/3%len(cuts)])
			}
		}
		switch f.id % 4 {
		case 0:
			return fmt.Sprintf("HQGO|1|%d|%s|%d|%d", f.id, f.place[0], 900+f.id, rand.Intn(200))
		case 1:
			return fmt.Sprintf("HQWORLD|%d|1|%d|0|%d|0|%s|%d|0", f.id, 900+f.id, 900+f.id, f.place[0], rand.Intn(200))
		case 2:
			return "HQASK|1|" + f.place[0]
		}
		return "HQASK|3|Grounds_Night"
	}
	at := strings.Join(f.place[1:], "|")
	for name, l := range f.foes { // (a random one)
		if f.rock && len(l) >= 3 {
			for _, boss := range []string{"Aragog0", "Basilisk0", "Peeves0"} { // (every other time)
				if at, ok := f.foes[boss]; ok && len(at) >= 3 && f.id%2 == 0 {
					name, l = boss, at
				}
			}
			var c [3]int
			for i := range c {
				v, _ := strconv.ParseFloat(l[i], 64)
				c[i] = int(v) + rand.Intn(3000) - 1500
			}
			return fmt.Sprintf("EN|%s|%d|%d|%d|0|100|walk|1|0|1|0|0", name, c[0], c[1], c[2])
		}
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
	// doors of Adv1Willow said to have shut, and the way through them; the
	// flying car's crash (FlyingFordCutscene)
	d := aimedDoors[rand.Intn(len(aimedDoors))]
	switch rand.Intn(24) {
	case 23: // the score of a challenge at its end, the rolling rock set off and put somewhere
		if f.id%2 == 0 {
			return "TS|" + []string{"0", "1", "-9", "999999999"}[rand.Intn(4)]
		}
		return "OR|" + []string{"2", "-1", "99999"}[rand.Intn(3)] + "|" + at + "|PatrolPoint1|" + strconv.Itoa(rand.Intn(2))
	case 22: // countdowns: started, stopped, no time left
		return "TM|" + []string{"GoldCardTimerManager0", "BeanRoomTimerManager0", "CountdownTimerManager1", "Harry0"}[rand.Intn(4)] + "|" + strconv.Itoa(rand.Intn(2)) + "|" + []string{"0", "-5", "nan", "999999999"}[rand.Intn(4)]
	case 21: // enemies: asked for without end, said to be gone, brought from nowhere
		who := fmt.Sprintf("%s%d", []string{"GNOME", "SpiderLarge", "firecrabSmall", "Harry"}[rand.Intn(4)], rand.Intn(12))
		plant := []string{"Tentacula", "SpikyPlant"}[rand.Intn(2)] + strconv.Itoa(rand.Intn(12))
		return []string{"ET|" + plant + "|" + []string{"5555", "9999", "-1", "", "1", strings.Repeat("5", 200)}[rand.Intn(6)], "ED|" + plant, "ET|" + who + "|5" + strconv.Itoa(rand.Intn(1000)), "EQ|" + who + "|1", "EL|" + who + "|0", "EO|" + who + "|0", "ER|" + strconv.Itoa(rand.Intn(20)-3) + "|" + who + "|" + at + "|0|99|" + who}[f.id%7]
	case 19: // a counter said to be complete, then one real switch of it, counted twice (Adv3DungeonQuest)
		return []string{"CT|Counter0||0|1", "CT|Counter0|Trigger12|2|1", "CT|Counter0|Trigger12|16|0", "CT|Counter0|?|0|0", "CT|RoundRobin0|=|-7|999999999", "CT|RoundRobin0|=|2|50"}[f.id%6]
	case 20: // ever more beans and creatures, then all of them said to be old (Ch1Rictusempra)
		return []string{"SW|SnailBeans1|100000|0", "SW|SPCrab01|100000|1", "SW|SnailBeans1|8|1"}[f.id%3]
	case 17: // switches that count (Ch4Spongify, Ch6WizardCard ...)
		return fmt.Sprintf("CT|%s%d|%s|%d|%d", []string{"Counter", "RoundRobin"}[rand.Intn(2)], rand.Intn(9), []string{"", "Trigger1", "firecrab0", "GNOME0", "Dispatcher2", "Harry0"}[rand.Intn(6)], rand.Intn(40)-10, rand.Intn(2))
	case 18: // what appears by an event
		return fmt.Sprintf("SW|%s|%d|%d", []string{"SPCrab01", "SPCrab03", "SnailBeans1", "Trap01", "Bean01", "SpawnThingy", "Harry"}[rand.Intn(7)], rand.Intn(300000)-10, rand.Intn(2))
	case 15: // what spells clear away
		return fmt.Sprintf("OB|%s%d|%d|%d", []string{"Ectoplasma", "DiffindoVines", "DiffindoRoots", "gargoyle", "spellTrigger"}[rand.Intn(5)], rand.Intn(30), rand.Intn(2), f.id)
	case 16:
		return fmt.Sprintf("OR|%d|%d,-999999999,x|PatrolPoint%d|%d", rand.Intn(3), rand.Intn(5000), rand.Intn(30), rand.Intn(2))
	case 14:
		return fmt.Sprintf("PGA|%d", rand.Intn(200000)-100000)
	case 11:
		return "PGASK"
	case 13:
		return fmt.Sprintf("PGH|%d|-7|999999999|x", rand.Intn(5000))
	case 12: // the host's progress, when nobody asked
		return fmt.Sprintf("PG|%d|-1|-1|-1|-1|0|0|0|0|99999,-5,9,9,9,9,9,9,9,9,9,9|127", 10*rand.Intn(19))
	case 7: // the guest's wishes: loads, saves, map changes, pauses
		return fmt.Sprintf("HQASK|%d|%s", 1+rand.Intn(3), []string{f.place[0], "Entryhall_hub", "Grounds_Night", "STARTUP", "../x"}[rand.Intn(5)])
	case 8:
		return fmt.Sprintf("HQASK|4|%d", rand.Intn(2))
	case 9: // the host's word
		return fmt.Sprintf("HQGO|%d|%d|%s|%d|%d", 1+rand.Intn(4), f.id, []string{f.place[0], "Entryhall_hub", "STARTUP", "1", "0"}[rand.Intn(5)], rand.Intn(3), rand.Intn(400)-100)
	case 10:
		return fmt.Sprintf("HQWORLD|%d|%d|%d|%d|%d|%d|%s|%d|%d", f.id, rand.Intn(2), rand.Intn(9), rand.Intn(9), f.id, rand.Intn(2), f.place[0], rand.Intn(400)-100, rand.Intn(2))
	case 4:
		return fmt.Sprintf("MV|%s|%d|%d|0|0|0|1000|%s|0,0,0|%s|0,0,0|%s", d[0], f.id, rand.Intn(2), d[1], d[1], d[1])
	case 5:
		return "GATE|" + f.place[0] + "|" + d[0] + "|1"
	case 6:
		return fmt.Sprintf("CUTSTART|%s|CutScene%d", f.place[0], []int{2, 7, 9}[rand.Intn(3)])
	case 0:
		return "UNSTUCK|1|" + f.place[0]
	case 1:
		return fmt.Sprintf("SP|%d|", rand.Intn(30)) + at + "|0|0|0|1|None|0|0|0"
	case 2:
		return fmt.Sprintf("GP|%d", rand.Intn(f.id))
	}
	return fmt.Sprintf("GB|%d|%d|%s|0|0|100|3", f.id, []int{rand.Intn(9), 99 + rand.Intn(105)}[f.id/7%2], at)
}

var aimedDoors = [][2]string{
	{"Mover18", "-1360,1312,-416"}, {"Mover18", "-1360,1568,-480"}, {"Mover25", "-1360,1312,-416"}, {"Mover25", "-1360,1568,-480"},
	{"Mover39", "-1200,672,-480"}, {"Mover39", "-1032,840,-416"}, {"Mover40", "-1200,672,-480"}, {"Mover40", "-1032,840,-416"},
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
	if f.high && !f.unasked { // (once the first cutscenes are over)
		if f.since.IsZero() {
			f.since = time.Now()
		}
		if time.Since(f.since) < muteAfter {
			return
		}
	}
	if f.swap { // the real go never arrives
		copy(p, bytes.ReplaceAll(p, []byte("|CUTGO|"), []byte("|CUTXX|")))
		copy(p, bytes.ReplaceAll(p, []byte("\nCUTGO|"), []byte("\nCUTXX|")))
	}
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
			send([]byte(lines[0] + "\n" + f.walk(l))) // still a player to the other game
		}
		if s := strings.Split(l, "|"); f.quick && s[0] == "S" && len(s) > 5 {
			s[2], s[3], s[4] = "3511", "-33", "1702"
			f.num[0]++
			send([]byte(fmt.Sprintf("%s\n%s\nR|0|%d|PICK|FinalStar0|-1|3511|-33|1702|1\n%s", lines[0], strings.Join(s, "|"), f.num[0], l)))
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
	if f.unasked {
		copy(p, bytes.ReplaceAll(p, []byte("|MSTATE|"), []byte("|XSTATE|")))
	}
	if f.high { // the real place never arrives
		copy(p, bytes.ReplaceAll(p, []byte("\nS|"), []byte("\nX|")))
	}
}

// matchFields: per message of a match the fields that make a light, a sound or
// a movement, and the two values they go to and fro between.
var matchFields = map[string][][3]string{
	"MOP": {{"7", "0.5", "0.5"}, {"8", "1", "2"}, {"9", "1", "90"}, {"10", "0.5", "0.5"}, {"11", "1", "2"}, {"12", "cast_Expelliarmus", "duel_charge"}, {"19", "1", "90"}},
	"MFH": {{"11", "Bump", "React"}, {"12", "0", "1"}},
	"MFS": {{"2", "0", "1000"}, {"4", "0", "1000"}, {"6", "0", "1"}},
	"MQH": {{"11", "Fall", "Hang"}, {"13", "0", "1"}, {"21", "0", "191"}},
	"MQS": {{"3", "0", "1"}, {"4", "0", "2000"}, {"5", "0", "2000"}, {"6", "1", "1000"}, {"7", "1", "100"}, {"9", "0", "1"}, {"10", "0", "1"}, {"11", "0", "1"}, {"17", "0", "1"}},
}

func (f *forger) aimMatch() string {
	if f.id%200 == 0 {
		return "HQGO|4|0|1" // the common pause
	}
	for i := len(f.real) - 1 - rand.Intn(20); i >= 0; i-- {
		p := strings.Split(f.real[i], "|")
		for _, c := range matchFields[p[0]] {
			if k, _ := strconv.Atoi(c[0]); k < len(p) {
				p[k] = c[1+f.id%2]
			}
		}
		if matchFields[p[0]] != nil || strings.HasPrefix(p[0], "MHT") || strings.HasPrefix(p[0], "MRF") || p[0] == "MSP" || p[0] == "MBB" || p[0] == "MDC" || p[0] == "MQV" {
			return strings.Join(p, "|")
		}
	}
	return "PING|1"
}

var hostileKinds = []string{"S", "HELLO", "HELLOACK", "PING", "PONG", "SP", "PICK", "LTRIG", "MAP", "MV", "OA", "OB", "OR", "CT", "TM", "TS", "SW", "EN",
	"ED", "EO", "EB", "ES", "EQ", "EL", "ET", "ER", "EP", "EC", "EH", "PD", "VN", "SG", "SH", "CN", "CG", "CB", "GC", "GA", "GB", "GP", "GI", "GN", "GL", "GF", "GX", "GS", "PGL", "PGM", "PGT", "PGC", "WW", "CUTSTART", "CUTGO", "CUTREADY", "CUTWAIT", "CUTDONE", "CUTBUSY", "CUTNO",
	"CUTWAKE", "SKIP", "SKIPGO", "SKIPALONE", "SPELLS", "PGASK", "PGH", "PGA", "PG", "PGX", "SAVEBOOK", "HQASK", "HQHAVE", "HQGO", "HQNO", "HQWORLD", "SAFE", "UNSTUCK", "REVIVE", "MSTATE", "MPLAYER", "MSEE",
	"MOP", "MAIM", "MHT", "MBB", "MDC", "MRF", "MSP", "MQH", "MQA", "MQS", "MQV", "MFH", "MFS", "MRESULT", "BYE", "LOADVOTE", "LOADGO", "LOADFORCE", "LOADSTOP", "SOLVE", "GATE", "RJHERE", "RJSAVED",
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

// aimHands: what is carried, thrown, sold and brought.
func (f *forger) aimHands() string {
	at := []string{"0,0,0", "999999999,-999999999,nan", strings.Join(f.place[1:], ",")}[rand.Intn(3)]
	any := []string{"0", "1", "-1", "2147483647", "nan", "x"}[rand.Intn(6)]
	who := "GNOME0"
	for name := range f.foes { // (a random one)
		who = name
		break
	}
	horklump := fmt.Sprintf("Horklumps%d", rand.Intn(40))
	switch f.id % 12 {
	case 0:
		return "EC|" + who
	case 1:
		return fmt.Sprintf("EO|%s|0|%d|1", who, rand.Intn(1024)-8)
	case 2:
		return "EH|" + horklump + "|1|" + []string{"", who, horklump}[rand.Intn(3)]
	case 3:
		return fmt.Sprintf("EH|%s|%d|%s|%s", horklump, rand.Intn(5), at, at)
	case 4:
		return fmt.Sprintf("PD|SpongifyPad%d", rand.Intn(40))
	case 5:
		return fmt.Sprintf("VN|%s%d|%s", []string{"GMaleSly", "GFemSly", "GMaleGry", "FredWeasley"}[rand.Intn(4)], rand.Intn(5), any)
	case 6:
		return "SG|" + any
	case 7, 8, 9:
		return fmt.Sprintf("ES|%d|SpiderSmall%d|SpiderSpawner%d|%s|%d|nan|999999|1e38|-5|99999|1e38|1|1|999", rand.Intn(5)-1, f.id, rand.Intn(14), strings.Join(f.place[1:], "|"), rand.Intn(65536))
	case 10:
		return "RJSAVED|a\r\x01\x7f b"
	}
	return fmt.Sprintf("EN|%s|%s|0|3|walk|1|0|1|0|0|%d", who, strings.Join(f.place[1:], "|"), rand.Intn(1<<16))
}
