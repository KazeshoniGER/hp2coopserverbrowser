package main

import (
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func tone(freq float64, rate, n int) []int16 {
	s := make([]int16, n)
	for i := range s {
		s[i] = int16(12000 * math.Sin(2*math.Pi*freq*float64(i)/float64(rate)))
	}
	return s
}

func crossings(s []int16) int {
	n := 0
	for i := 1; i < len(s); i++ {
		if s[i-1] < 0 && s[i] >= 0 {
			n++
		}
	}
	return n
}

func TestPitchedKeepsLength(t *testing.T) {
	in := tone(220, 22050, 22050)
	for _, p := range []float64{0.55, 0.78, 1, 1.22, 1.7} {
		out := pitched(in, 22050, p)
		if len(out) != len(in) {
			t.Fatalf("pitch %v: %d samples of %d", p, len(out), len(in))
		}
		got := float64(crossings(out[2000:20000])) / float64(crossings(in[2000:20000]))
		if math.Abs(got-p) > 0.03*p {
			t.Errorf("pitch %v: heard %.3f", p, got)
		}
	}
	for _, n := range []int{0, 1, 50, 900} {
		if len(pitched(in[:n], 22050, 0.7)) != n {
			t.Errorf("%d samples: another length", n)
		}
	}
}

func TestSoundPackageRoundTrip(t *testing.T) {
	f := filepath.Join(t.TempDir(), "V.uax")
	in := []*usound{{name: "PC_Hry_A", rate: 22050, pcm: tone(300, 22050, 5000), lips: []byte("lips")}, {name: "ouch1", rate: 16000, pcm: tone(200, 16000, 70)}}
	if err := os.WriteFile(f, soundPackage(in), 0o644); err != nil {
		t.Fatal(err)
	}
	k, err := readPackage(f)
	if err != nil || len(k.exps) != 2 {
		t.Fatal(err, k)
	}
	for i, e := range k.exps {
		s, err := k.sound(e)
		if err != nil || s.name != in[i].name || s.rate != in[i].rate || len(s.pcm) != len(in[i].pcm) || s.pcm[30] != in[i].pcm[30] || string(s.lips) != string(in[i].lips) {
			t.Fatal(i, err, s)
		}
	}
}

// Broken files must not stop the launcher.
func TestBrokenSoundPackage(t *testing.T) {
	f := filepath.Join(t.TempDir(), "V.uax")
	good := soundPackage([]*usound{{name: "ouch1", rate: 22050, pcm: tone(300, 22050, 500)}})
	for i := 0; i < len(good); i += 7 {
		for _, b := range [][]byte{good[:i], append(append(append([]byte{}, good[:i]...), 0xFF, 0xFF, 0xFF, 0x7F), good[min(i+4, len(good)):]...)} {
			if err := os.WriteFile(f, b, 0o644); err != nil {
				t.Fatal(err)
			}
			if k, err := readPackage(f); err == nil {
				for _, e := range k.exps {
					_, _ = k.sound(e)
				}
			}
		}
	}
}

// HP2_VOICE=<game folder>;<original HPSounds.u>;<out>: the player's own files.
func TestRealVoices(t *testing.T) {
	arg := strings.Split(os.Getenv("HP2_VOICE"), ";")
	if len(arg) != 3 {
		t.Skip("no game")
	}
	sys := filepath.Join(arg[0], "system")
	orig, err := readPackage(arg[1])
	if err != nil {
		t.Fatal(err)
	}
	m212, err := readPackage(filepath.Join(sys, "HPSounds.u"))
	if err != nil {
		t.Fatal(err)
	}
	wav := map[string]*usound{}
	for _, e := range m212.exps {
		if s, err := m212.sound(e); err == nil {
			wav[strings.ToLower(e.name)] = s
		}
	}
	n, far, worst := 0, 0, 0
	for _, e := range orig.exps {
		s, err := orig.sound(e)
		w := wav[strings.ToLower(e.name)]
		if err != nil || w == nil || !harryCry(e.name) || len(s.pcm) != len(w.pcm) {
			continue
		}
		n++
		d := 0
		for i := range s.pcm {
			d = max(d, int(math.Abs(float64(s.pcm[i])-float64(w.pcm[i]))))
		}
		worst = max(worst, d)
		if d > 600 {
			far++
		}
	}
	t.Logf("decoded like M212: %d compared, %d far off, worst %d", n, far, worst)
	for _, ext := range []string{"int", "ger"} {
		for _, p := range []float64{0.78, 1.22} {
			at := time.Now()
			out := filepath.Join(arg[2], "V_"+ext+"_"+itoa(int(p*100))+".uax")
			if err := makeVoice(out, speechFile(sys, ext), filepath.Join(sys, "HPSounds.u"), p, true); err != nil {
				t.Fatal(ext, err)
			}
			k, err := readPackage(out)
			if err != nil {
				t.Fatal(err)
			}
			t.Logf("%s %.2f: %d sounds, %d bytes, %v", ext, p, len(k.exps), len(k.b), time.Since(at))
			for _, e := range k.exps {
				if strings.EqualFold(e.name, "PC_Hry_SpellCast_02a") || strings.EqualFold(e.name, "ouch3") {
					if s, err := k.sound(e); err == nil {
						_ = os.WriteFile(filepath.Join(arg[2], ext+itoa(int(p*100))+e.name+".wav"), wavBytes(s.pcm, s.rate), 0o644)
					}
				}
			}
		}
	}
}
