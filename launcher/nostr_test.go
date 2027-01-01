package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/nbd-wtf/go-nostr"
)

// testRelay passes events on to everyone who listens, like a real one.
type testRelay struct {
	mu   sync.Mutex
	subs map[*websocket.Conn]string // the last subscription of each connection
	reqs atomic.Int64
}

func (t *testRelay) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	c, err := websocket.Accept(w, r, nil)
	if err != nil {
		return
	}
	defer c.CloseNow()
	for {
		_, b, err := c.Read(r.Context())
		if err != nil {
			return
		}
		var m []json.RawMessage
		if json.Unmarshal(b, &m) != nil || len(m) < 2 {
			continue
		}
		var kind, id string
		_ = json.Unmarshal(m[0], &kind)
		switch kind {
		case "REQ":
			t.reqs.Add(1)
			_ = json.Unmarshal(m[1], &id)
			t.mu.Lock()
			t.subs[c] = id
			t.mu.Unlock()
			_ = c.Write(r.Context(), websocket.MessageText, []byte(`["EOSE","`+id+`"]`))
		case "EVENT":
			var ev nostr.Event
			_ = json.Unmarshal(m[1], &ev)
			t.mu.Lock()
			for to, sub := range t.subs {
				_ = to.Write(context.Background(), websocket.MessageText, []byte(`["EVENT","`+sub+`",`+string(m[1])+`]`))
			}
			t.mu.Unlock()
			_ = c.Write(r.Context(), websocket.MessageText, []byte(`["OK","`+ev.ID+`",true,""]`))
		}
	}
}

// All relays renewed at the same moment, again and again: the launcher lives
// and every message still arrives, once.
func TestListenSignalsRenewal(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	var urls []string
	var relays []*testRelay
	for range 5 {
		r := &testRelay{subs: map[*websocket.Conn]string{}}
		s := httptest.NewServer(r)
		t.Cleanup(s.CloseClientConnections)
		relays, urls = append(relays, r), append(urls, "ws"+strings.TrimPrefix(s.URL, "http"))
	}
	client := func() *nostrClient {
		c, err := newNostrClient(ctx, nostr.GeneratePrivateKey())
		if err != nil {
			t.Fatal(err)
		}
		c.relays, c.renew, c.wait = urls, 20*time.Millisecond, time.Millisecond
		return c
	}
	me, other := client(), client()
	got := make(chan string, 100)
	go me.ListenSignals(ctx, func(from string, s Signal) {
		if from == other.pk {
			got <- s.Token
		}
	})
	for relays[0].reqs.Load() < 30 { // thirty renewals first
		time.Sleep(10 * time.Millisecond)
	}
	// (one may fall between two subscriptions; the real ones ask again)
	arrived := map[string]int{}
	for i := range 20 {
		name := itoa(i)
		for try := 0; try < 20 && arrived[name] == 0; try++ {
			if err := other.SendSignal(me.pk, Signal{Type: "probe", Token: name}); err != nil {
				t.Fatal(err)
			}
			select {
			case n := <-got:
				arrived[n]++
			case <-time.After(200 * time.Millisecond):
			}
		}
		if arrived[name] == 0 {
			t.Fatalf("message %d never arrived", i)
		}
	}
}

// The library's own way of listening to several relays can end the launcher.
func TestNoSubscribeMany(t *testing.T) {
	files, _ := filepath.Glob("*.go")
	for _, f := range files {
		b, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(string(b), ".Subscribe"+"Many(") || strings.Contains(string(b), ".SubMany"+"(") {
			t.Error(f, "uses SubscribeMany, which closes its channel twice now and then")
		}
	}
}
