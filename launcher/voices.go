package main

// Voices: a character speaks with Harry's voice, higher or lower. The engine
// can only change the pitch by playing faster or slower, so a deep voice would
// drag. The launcher therefore makes the sounds itself, from the player's own
// game files: pitched, but as long as before. They go into two small sound
// packages in the player's instance (CoopVoiceMe, CoopVoiceMate).

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"log"
	"math"
	"os"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"strconv"
	"strings"
	"sync"
	"time"
)

// maxVoiceStep: the player's own shift, in half tones up or down.
const maxVoiceStep = 6

func cleanVoice(step int) int { return min(max(step, -maxVoiceStep), maxVoiceStep) }

// characterPitch is the pitch (1 = Harry's) of a character with the player's
// own shift.
func characterPitch(id string, step int) float64 {
	p := 1.0
	base, _, _ := splitCharID(id)
	if c := findChar(base); c != nil {
		p = voicePitch[c.Voice]
		if c.Voice == "boy" || c.Voice == "" {
			p = boyPitch(c.ID)
		}
	}
	return p * math.Pow(2, float64(cleanVoice(step))/12)
}

// ---------- reading ----------

var errPackage = errors.New("not a readable sound package")

// upkg is an Unreal package read as far as its sounds need it.
type upkg struct {
	b     []byte
	ver   int
	names []string
	exps  []uexport
}

type uexport struct {
	name      string
	size, off int
}

// ureader reads package data; past the end it stays at zero and sets bad.
type ureader struct {
	b   []byte
	p   int
	bad bool
}

func (r *ureader) take(n int) []byte {
	if r.bad || n < 0 || r.p < 0 || n > len(r.b)-r.p {
		r.bad = true
		return nil
	}
	r.p += n
	return r.b[r.p-n : r.p]
}

func (r *ureader) i32() int {
	if b := r.take(4); b != nil {
		return int(int32(binary.LittleEndian.Uint32(b)))
	}
	return 0
}

func (r *ureader) u8() int {
	if b := r.take(1); b != nil {
		return int(b[0])
	}
	return 0
}

// index reads a compact index.
func (r *ureader) index() int {
	x := r.u8()
	v := x & 63
	if x&64 != 0 {
		for sh := 6; sh < 32; sh += 7 {
			y := r.u8()
			v |= (y & 127) << sh
			if y&128 == 0 {
				break
			}
		}
	}
	if x&128 != 0 {
		return -v
	}
	return v
}

func readPackage(path string) (*upkg, error) {
	if st, err := os.Stat(path); err != nil {
		return nil, err
	} else if st.Size() > 512<<20 {
		return nil, errPackage
	}
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	r := &ureader{b: b}
	if uint32(r.i32()) != 0x9E2A83C1 {
		return nil, errPackage
	}
	k := &upkg{b: b, ver: r.i32() & 0xFFFF}
	r.i32()
	nn, no, en, eo := r.i32(), r.i32(), r.i32(), r.i32()
	if r.bad || nn < 1 || en < 1 || nn > len(b) || en > len(b) || k.ver < 64 {
		return nil, errPackage
	}
	r.p = no
	for i := 0; i < nn && !r.bad; i++ {
		k.names = append(k.names, strings.TrimRight(string(r.take(r.index())), "\x00"))
		r.i32()
	}
	r.p = eo
	for i := 0; i < en && !r.bad; i++ {
		r.index()
		r.index()
		r.i32()
		n := r.index()
		r.i32()
		e := uexport{size: r.index()}
		if e.size > 0 {
			e.off = r.index()
		}
		if n < 0 || n >= len(k.names) {
			return nil, errPackage
		}
		e.name = k.names[n]
		k.exps = append(k.exps, e)
	}
	if r.bad {
		return nil, errPackage
	}
	return k, nil
}

// usound is one sound: 16 bit, one channel. lips: the lip movements stored
// behind it (they fit as long as the sound keeps its length).
type usound struct {
	name string
	rate int
	pcm  []int16
	lips []byte
}

const (
	sndLips = 0x80 // lip movements follow
	sndMaxN = 1 << 24
)

func (k *upkg) sound(e uexport) (*usound, error) {
	if e.off < 0 || e.size < 40 || e.size > len(k.b)-e.off {
		return nil, errPackage
	}
	r := &ureader{b: k.b[:e.off+e.size], p: e.off}
	if r.index() != 0 { // properties: none
		return nil, errPackage
	}
	if k.ver >= 115 {
		r.index()
	}
	f := r.index()
	if f < 0 || f >= len(k.names) {
		return nil, errPackage
	}
	flags := r.i32()
	r.i32() // seconds
	n := r.i32()
	r.i32() // bits
	channels, rate := r.i32(), r.i32()
	r.i32() // where the sound ends
	data := r.take(r.index())
	if r.bad {
		return nil, errPackage
	}
	s := &usound{name: e.name}
	if flags&sndLips != 0 {
		r.i32()                                 // where they end
		s.lips = bytes.Clone(r.take(r.index())) // (not the whole file kept with it)
		if r.bad {
			return nil, errPackage
		}
	}
	var err error
	switch strings.ToLower(k.names[f]) {
	case "xa":
		if channels != 1 || rate < 8000 || rate > 48000 || n < 1 || n > sndMaxN {
			return nil, errPackage
		}
		s.rate, s.pcm = rate, decodeXA(data, n)
	case "wav":
		s.rate, s.pcm, err = decodeWAV(data)
	default:
		err = errPackage
	}
	if err != nil || len(s.pcm) == 0 {
		return nil, errPackage
	}
	return s, nil
}

// decodeXA: the game's compressed speech, 28 samples in 15 bytes.
func decodeXA(data []byte, n int) []int16 {
	c1 := [16]int{0, 240, 460, 392}
	c2 := [16]int{0, 0, -208, -220}
	n = min(n, len(data)/15*28)
	out := make([]int16, 0, n)
	p1, p2 := 0, 0
	for ; len(data) >= 15 && len(out) < n; data = data[15:] {
		a, b := c1[data[0]>>4], c2[data[0]>>4]
		shift := 20 - int(data[0]&15)
		for i := 0; i < 28; i++ {
			x := data[1+i/2]
			if i%2 == 0 {
				x >>= 4
			}
			v := int(int8(x<<4)>>4) << shift
			v = min(max((v+p1*a+p2*b+128)>>8, -32768), 32767)
			p2, p1 = p1, v
			if len(out) < n {
				out = append(out, int16(v))
			}
		}
	}
	return out
}

func decodeWAV(b []byte) (rate int, pcm []int16, err error) {
	if len(b) < 12 || string(b[:4]) != "RIFF" || string(b[8:12]) != "WAVE" {
		return 0, nil, errPackage
	}
	channels := 0
	for b = b[12:]; len(b) >= 8; {
		id, n := string(b[:4]), int(binary.LittleEndian.Uint32(b[4:]))
		b = b[8:]
		n = min(max(n, 0), len(b))
		switch id {
		case "fmt ":
			if n < 16 || binary.LittleEndian.Uint16(b) != 1 || binary.LittleEndian.Uint16(b[14:]) != 16 {
				return 0, nil, errPackage
			}
			channels, rate = int(binary.LittleEndian.Uint16(b[2:])), int(binary.LittleEndian.Uint32(b[4:]))
		case "data":
			if channels < 1 || channels > 2 || rate < 8000 || rate > 48000 {
				return 0, nil, errPackage
			}
			for i := 0; i+2*channels <= n; i += 2 * channels {
				v := 0
				for c := 0; c < channels; c++ {
					v += int(int16(binary.LittleEndian.Uint16(b[i+2*c:])))
				}
				pcm = append(pcm, int16(v/channels))
			}
			return rate, pcm, nil
		}
		b = b[min(n+n%2, len(b)):]
	}
	return 0, nil, errPackage
}

// ---------- pitch ----------

// pitched plays the sound at another pitch and keeps its length: pieces of
// the faster or slower sound, laid over each other where they match best.
func pitched(in []int16, rate int, pitch float64) []int16 {
	if len(in) == 0 || math.Abs(pitch-1) < 0.004 {
		return in
	}
	// (1) read faster or slower: right pitch, wrong length
	n := int(float64(len(in)) / pitch)
	fast := make([]float64, n)
	for i := range fast {
		x := float64(i) * pitch
		j := int(x)
		f := x - float64(j)
		at := func(k int) float64 { return float64(in[min(max(k, 0), len(in)-1)]) }
		a, b, c, d := at(j-1), at(j), at(j+1), at(j+2)
		fast[i] = b + 0.5*f*(c-a+f*(2*a-5*b+4*c-d+f*(3*(b-c)+d-a)))
	}
	// (2) back to the old length
	win := rate / 25 // 40 ms
	hop := win / 2
	seek := rate / 80 // the length of one wave of a deep voice
	out := make([]float64, len(in)+win)
	prev := 0 // where the piece before was taken
	for o := 0; o < len(in); o += hop {
		at := int(float64(o) / pitch)
		if o > 0 {
			at = bestMatch(fast, prev+hop, at, seek, hop)
		}
		for i := 0; i < win; i++ {
			if at+i < 0 || at+i >= n {
				continue
			}
			w := 0.5 - 0.5*math.Cos(2*math.Pi*float64(i)/float64(win))
			if o == 0 && i < hop {
				w = 1
			}
			out[o+i] += w * fast[at+i]
		}
		prev = at
	}
	pcm := make([]int16, len(in))
	for i := range pcm {
		pcm[i] = int16(min(max(math.Round(out[i]), -32768), 32767))
	}
	return pcm
}

// bestMatch: the place near "want" where the sound goes on most like it does
// at "from".
func bestMatch(s []float64, from, want, seek, n int) int {
	if from+n > len(s) {
		return want
	}
	best, top := want, math.Inf(-1)
	for at := max(want-seek, 0); at <= want+seek && at+n <= len(s); at++ {
		dot, e := 0.0, 1.0
		for i := 0; i < n; i += 2 {
			dot += s[from+i] * s[at+i]
			e += s[at+i] * s[at+i]
		}
		if v := dot / math.Sqrt(e); v > top {
			best, top = at, v
		}
	}
	return best
}

// ---------- writing ----------

type uwriter struct{ b []byte }

func (w *uwriter) i32(v int) { w.b = binary.LittleEndian.AppendUint32(w.b, uint32(int32(v))) }

func (w *uwriter) index(v int) {
	x := 0
	if v < 0 {
		x, v = 128, -v
	}
	x |= v & 63
	v >>= 6
	if v > 0 {
		x |= 64
	}
	w.b = append(w.b, byte(x))
	for v > 0 {
		x = v & 127
		if v >>= 7; v > 0 {
			x |= 128
		}
		w.b = append(w.b, byte(x))
	}
}

func wavBytes(pcm []int16, rate int) []byte {
	w := &uwriter{b: make([]byte, 0, 44+2*len(pcm))}
	w.b = append(w.b, "RIFF"...)
	w.i32(36 + 2*len(pcm))
	w.b = append(w.b, "WAVEfmt "...)
	w.i32(16)
	w.i32(1 | 1<<16)
	w.i32(rate)
	w.i32(2 * rate)
	w.i32(2 | 16<<16)
	w.b = append(w.b, "data"...)
	w.i32(2 * len(pcm))
	for _, v := range pcm {
		w.b = binary.LittleEndian.AppendUint16(w.b, uint16(v))
	}
	return w.b
}

// soundPackage builds a package as the game's own (version 79).
func soundPackage(sounds []*usound) []byte {
	names := []string{"None", "wav", "Core", "Engine", "Package", "Class", "Sound"}
	first := len(names)
	for _, s := range sounds {
		names = append(names, s.name)
	}
	const header = 64
	w := &uwriter{b: make([]byte, header)}
	nameAt := len(w.b)
	for i, n := range names {
		w.index(len(n) + 1)
		w.b = append(append(w.b, n...), 0)
		if i == 0 {
			w.i32(0x04070410) // as the engine marks "None"
		} else {
			w.i32(0x00070010)
		}
	}
	at := make([][2]int, len(sounds))
	for i, s := range sounds {
		start := len(w.b)
		data := wavBytes(s.pcm, s.rate)
		w.index(0)
		w.index(1)
		if len(s.lips) > 0 {
			w.i32(sndLips)
		} else {
			w.i32(0)
		}
		w.i32(int(int32(math.Float32bits(float32(len(s.pcm)) / float32(s.rate)))))
		w.i32(len(s.pcm))
		w.i32(16)
		w.i32(1)
		w.i32(s.rate)
		size := &uwriter{}
		size.index(len(data))
		w.i32(len(w.b) + 4 + len(size.b) + len(data))
		w.b = append(append(w.b, size.b...), data...)
		if len(s.lips) > 0 {
			size = &uwriter{}
			size.index(len(s.lips))
			w.i32(len(w.b) + 4 + len(size.b) + len(s.lips))
			w.b = append(append(w.b, size.b...), s.lips...)
		}
		at[i] = [2]int{len(w.b) - start, start}
	}
	importAt := len(w.b)
	for _, im := range [][4]int{{2, 4, 0, 2}, {2, 4, 0, 3}, {2, 5, -2, 6}} { // Core, Engine, Engine.Sound
		w.index(im[0])
		w.index(im[1])
		w.i32(im[2])
		w.index(im[3])
	}
	exportAt := len(w.b)
	for i := range sounds {
		w.index(-3) // class: Engine.Sound
		w.index(0)
		w.i32(0)
		w.index(first + i)
		w.i32(0x000F0004) // public, for every kind of game
		w.index(at[i][0])
		w.index(at[i][1])
	}
	h := &uwriter{}
	magic := uint32(0x9E2A83C1)
	h.i32(int(int32(magic)))
	h.i32(79)
	h.i32(1)
	for _, v := range []int{len(names), nameAt, len(sounds), exportAt, 3, importAt} {
		h.i32(v)
	}
	sum := uint32(2166136261) // its id: the same content, the same id
	for _, b := range w.b[header:] {
		sum = (sum ^ uint32(b)) * 16777619
	}
	for i := 0; i < 4; i++ {
		h.i32(int(int32(sum * uint32(2*i+1))))
	}
	h.i32(1)
	h.i32(len(sounds))
	h.i32(len(names))
	copy(w.b, h.b)
	return w.b
}

// ---------- the players' voices ----------

// harryLine: a line of Harry's in the speech package (also in another case);
// harryCry: what he calls out while playing.
func harryLine(name string) bool { return strings.HasPrefix(strings.ToLower(name), "pc_hry_") }

func harryShout(name string) bool {
	n := strings.ToLower(name)
	return strings.HasPrefix(n, "pc_hry_spellcast_") || strings.HasPrefix(n, "pc_hry_hryduel")
}

var harryCries = map[string]bool{"oof1": true, "oof2": true, "jump1": true, "jump2": true, "jump3": true,
	"hry_jump01": true, "hry_jump02": true, "hry_jump03": true, "hry_jump04": true, "falldeep2": true, "pull_up3": true,
	"emotiveharry5_a_pullup5": true, "emotiveharry5_b_pullup6": true}

func harryCry(name string) bool {
	n := strings.ToLower(name)
	return harryCries[n] || strings.HasPrefix(n, "ouch") || strings.HasPrefix(n, "landing") || strings.HasPrefix(n, "pc_hry_faint")
}

// speechFile is the speech package the game will use, "" if there is none.
func speechFile(sysDir, ext string) string {
	want := "alldialog." + ext + "_uax"
	if ext == "int" || ext == "" {
		want = "alldialog.uax"
	}
	entries, _ := os.ReadDir(soundsDir(sysDir))
	for _, e := range entries {
		if strings.EqualFold(e.Name(), want) {
			return filepath.Join(soundsDir(sysDir), e.Name())
		}
	}
	return ""
}

// makeVoice writes the package for one voice; all: his spoken lines too.
func makeVoice(out, speech, cries string, pitch float64, all bool) error {
	key := fmt.Sprintf("1 %.4f %v", pitch, all)
	for _, f := range []string{speech, cries} {
		st, err := os.Stat(f)
		if err != nil {
			return err
		}
		key += fmt.Sprintf(" %d %d", st.Size(), st.ModTime().UnixNano())
	}
	note := strings.TrimSuffix(out, filepath.Ext(out)) + ".txt"
	if old, err := os.ReadFile(note); err == nil {
		// (with its size: a package cut short is made again)
		if st, err := os.Stat(out); err == nil && string(old) == fmt.Sprintf("%s = %d", key, st.Size()) {
			return nil
		}
	}
	_ = os.Remove(note)
	var sounds []*usound
	have := map[string]bool{}
	var work sync.WaitGroup
	slots := make(chan struct{}, max(runtime.NumCPU()/2, 1))
	for i, f := range []string{speech, cries} {
		k, err := readPackage(f)
		if err != nil {
			return err
		}
		for _, e := range k.exps {
			if (i == 0 && !harryShout(e.name) && !(all && harryLine(e.name))) || (i == 1 && !harryCry(e.name)) || have[strings.ToLower(e.name)] {
				continue
			}
			s, err := k.sound(e)
			if err != nil {
				continue // the mod then plays the game's own
			}
			work.Go(func() {
				slots <- struct{}{}
				s.pcm = pitched(s.pcm, s.rate, pitch)
				<-slots
			})
			have[strings.ToLower(e.name)] = true
			sounds = append(sounds, s)
		}
	}
	work.Wait()
	if len(sounds) == 0 {
		return errPackage
	}
	b := soundPackage(sounds)
	if err := os.WriteFile(out+".new", b, 0o644); err != nil {
		return err
	}
	if err := os.Rename(out+".new", out); err != nil {
		_ = os.Remove(out + ".new")
		return err
	}
	return os.WriteFile(note, fmt.Appendf(nil, "%s = %d", key, len(b)), 0o644)
}

var voicesMu sync.Mutex // one at a time writes them

// prepareVoice makes a player's own voice as soon as he is ready: then the
// start of the game does not wait for it.
func prepareVoice(gameRoot, player, lang, id string, step int) {
	sysDir := filepath.Join(instanceDir(gameRoot, player), "System")
	if _, err := os.Stat(filepath.Join(sysDir, "game.exe")); err != nil {
		return // the first start makes the folder
	}
	ext := gameLanguage(sysDir, lang)
	if ext == "" {
		ext = configuredLanguage(sysDir)
	}
	(&coopIni{Character: id, Voice: step, Solo: true}).makeVoices(sysDir, ext)
}

// makeVoices has the sounds of both players ready for the game. Without them
// (no speech in this game, a full disk) the mod changes the speed instead.
func (c *coopIni) makeVoices(sysDir, ext string) {
	voicesMu.Lock()
	defer voicesMu.Unlock()
	defer debug.FreeOSMemory() // the game needs it now
	speech, cries := speechFile(sysDir, speechFor(sysDir, ext)), filepath.Join(sysDir, "HPSounds.u")
	render := func(name, id string, step int, all bool) bool {
		pitch := characterPitch(id, step)
		if speech == "" || math.Abs(pitch-1) < 0.004 {
			return false
		}
		if err := makeVoice(filepath.Join(sysDir, name), speech, cries, pitch, all); err != nil {
			log.Println("voice "+name+":", err)
			return false
		}
		return true
	}
	at := time.Now()
	c.VoiceMe = render("CoopVoiceMe.u", c.Character, c.Voice, true)
	c.VoiceMate = !c.Solo && render("CoopVoiceMate.u", c.PeerCharacter, c.PeerVoice, false)
	log.Printf("voices: %v %v, %v", c.VoiceMe, c.VoiceMate, time.Since(at).Round(time.Millisecond))
}

func voiceStep(s string) int {
	n, _ := strconv.Atoi(s)
	return cleanVoice(n)
}

// sampleLine keeps the line voiceSample plays, so it is read only once.
var sampleLine struct {
	sync.Mutex
	from string
	s    *usound // nil: the file has no such line
}

// voiceSample is a line of Harry's to listen to ("Flipendo!"), as id would
// say it.
func voiceSample(gameRoot, lang, id string, step int) ([]byte, error) {
	sys := filepath.Join(gameRoot, "System")
	f := speechFile(sys, speechFor(sys, gameLanguage(sys, lang)))
	sampleLine.Lock()
	defer sampleLine.Unlock()
	if f == "" {
		return nil, errPackage
	}
	if sampleLine.from != f {
		k, err := readPackage(f)
		if err != nil {
			return nil, err
		}
		sampleLine.from, sampleLine.s = f, nil
		for _, e := range k.exps {
			if strings.EqualFold(e.name, "PC_Hry_SpellCast_02a") {
				sampleLine.s, _ = k.sound(e)
			}
		}
	}
	s := sampleLine.s
	if s == nil {
		return nil, errPackage
	}
	return wavBytes(pitched(s.pcm, s.rate, characterPitch(id, step)), s.rate), nil
}
