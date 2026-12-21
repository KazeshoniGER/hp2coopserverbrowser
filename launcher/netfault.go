package main

import (
	"fmt"
	"math/rand"
	"time"
)

// netFault makes the way to the partner bad on purpose, for tests (flag
// -net-fault): every game packet is late, by a different time each (so they
// change places), and some are lost.
type netFault struct {
	delay, jitter time.Duration
	loss          float64 // 0..1
}

// testFault is set once at start, before any game runs. nil: off.
var testFault *netFault

// syncCheck: the mod compares both games and logs what differs (test flags
// -sync-check and -net-fault; see CoopExtCheck.uc).
var syncCheck bool

// slowFPS makes our game this slow, for tests (flag -test-fps; 0: off).
var slowFPS int

// breakLink makes the games start their connection over, for tests (flag
// -test-break).
var breakLink bool

// playTest makes the games play a few steps by themselves, for tests (flag
// -test-play).
var playTest bool

// hostileCarry adds bad packets of a hostile partner (test build, hostile.go).
var hostileCarry func(p []byte, send func([]byte))

// parseNetFault reads "delay ms,jitter ms,loss percent".
func parseNetFault(s string) (*netFault, error) {
	var delay, jitter, loss int
	if n, err := fmt.Sscanf(s, "%d,%d,%d", &delay, &jitter, &loss); n != 3 || err != nil {
		return nil, fmt.Errorf("-net-fault: want delay,jitter,loss (e.g. 75,40,5), got %q", s)
	}
	if delay < 0 || delay > 5000 || jitter < 0 || jitter > 5000 || loss < 0 || loss > 100 {
		return nil, fmt.Errorf("-net-fault: %q is out of range", s)
	}
	return &netFault{delay: time.Duration(delay) * time.Millisecond,
		jitter: time.Duration(jitter) * time.Millisecond, loss: float64(loss) / 100}, nil
}

// carry sends p with send: at once without a fault, else late or never.
func (f *netFault) carry(p []byte, send func([]byte)) {
	if hostileCarry != nil {
		hostileCarry(p, send)
	}
	if f == nil {
		send(p)
		return
	}
	if rand.Float64() < f.loss {
		return
	}
	d := f.delay
	if f.jitter > 0 {
		d += time.Duration(rand.Int63n(int64(f.jitter)))
	}
	time.AfterFunc(d, func() { send(p) })
}
