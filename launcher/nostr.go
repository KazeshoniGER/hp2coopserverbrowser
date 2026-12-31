package main

import (
	"context"
	"encoding/json"
	"fmt"
	"strconv"
	"time"

	"github.com/nbd-wtf/go-nostr"
	"github.com/nbd-wtf/go-nostr/nip44"
)

// Public Nostr relays are used only as a meeting point: the lobby list and
// the (encrypted) connection handshake. Game traffic never goes through them.
// Chosen for delivering the ephemeral handshake reliably (measured 12/2026;
// relay.nostr.band went offline, relay.damus.io rate-limits it).
var defaultRelays = []string{
	"wss://nos.lol",
	"wss://relay.primal.net",
	"wss://nostr.mom",
	"wss://relay.snort.social",
	"wss://offchain.pub",
}

const (
	appTag        = "hp2coop-v1"
	kindLobby     = 30078 // addressable app data: one lobby per host key
	kindSignal    = 21078 // ephemeral: relays forward but do not store
	lobbyDTag     = "hp2coop-lobby"
	lobbyTTL      = 90 * time.Second
	lobbyInterval = 30 * time.Second
	protoVersion  = 1
	maxSignalSize = 48 * 1024 // encrypted handshake incl. connection info
	maxLobbySize  = 2 * 1024
	maxLobbies    = 200
	maxSeen       = 20000
	// The clocks of two PCs may differ by this much. What is older or from
	// further ahead is an old message sent again, or a lobby made to stay
	// in the list.
	clockSlack = 5 * time.Minute
)

// timely: the message was signed about now.
func timely(at nostr.Timestamp) bool {
	d := time.Since(at.Time())
	return d < clockSlack && d > -clockSlack
}

// LobbyInfo is the public part of a lobby (visible to everyone).
type LobbyInfo struct {
	ID       string `json:"id"` // host public key
	Name     string `json:"name"`
	HostName string `json:"hostName"`
	Locked   bool   `json:"locked"`
	Players  int    `json:"players"`
	Max      int    `json:"max"`
	Version  int    `json:"version"`
	App      string `json:"app,omitempty"`  // the host's launcher version
	Game     string `json:"game,omitempty"` // the host's Extended Mod: version, add-ons (extended.go)
	Closed   bool   `json:"closed,omitempty"`
	Seen     int64  `json:"seen"`
}

// Signal is the private, encrypted handshake between two launchers.
type Signal struct {
	Type      string `json:"type"` // join | answer | reject | resume | resume-ok | resume-no | probe | probe-state | resume-bye
	Name      string `json:"name,omitempty"`
	Character string `json:"character,omitempty"`
	Voice     int    `json:"voice,omitempty"` // with Character
	Password  string `json:"password,omitempty"`
	SDP       string `json:"sdp,omitempty"`
	Reason    string `json:"reason,omitempty"`
	Token     string `json:"token,omitempty"`    // rejoin secret (resume, probe, resume-bye)
	Map       string `json:"map,omitempty"`      // resume-ok: the host's current map
	NoRevive  bool   `json:"noRevive,omitempty"` // resume-ok: reviving switched off
	Re        string `json:"re,omitempty"`       // answer, resume-ok: which offer it answers (offerTag); probe, probe-state: which question
	Version   int    `json:"version"`
}

type nostrClient struct {
	sk     string
	pk     string
	relays []string
	pool   *nostr.SimplePool
	ctx    context.Context
}

func newNostrClient(ctx context.Context, sk string) (*nostrClient, error) {
	pk, err := nostr.GetPublicKey(sk)
	if err != nil {
		return nil, err
	}
	return &nostrClient{sk: sk, pk: pk, relays: defaultRelays, pool: nostr.NewSimplePool(ctx), ctx: ctx}, nil
}

func (c *nostrClient) publish(ev nostr.Event) error {
	if err := ev.Sign(c.sk); err != nil {
		return err
	}
	// Done as soon as one relay took it; the slower ones finish in the
	// background (a dead relay would otherwise hold everything for 8 s).
	ctx, cancel := context.WithTimeout(c.ctx, 8*time.Second)
	results := c.pool.PublishMany(ctx, c.relays, ev)
	var lastErr error
	for res := range results {
		if res.Error == nil {
			go func() {
				for range results {
				}
				cancel()
			}()
			return nil
		}
		lastErr = res.Error
	}
	cancel()
	if lastErr == nil {
		lastErr = fmt.Errorf("no relay reachable")
	}
	return lastErr
}

func (c *nostrClient) PublishLobby(info LobbyInfo) error {
	b, _ := json.Marshal(info)
	ttl := lobbyTTL
	if info.Closed {
		ttl = 5 * time.Second
	}
	ev := nostr.Event{
		Kind:      kindLobby,
		CreatedAt: nostr.Now(),
		Tags: nostr.Tags{
			{"d", lobbyDTag},
			{"t", appTag},
			{"expiration", strconv.FormatInt(time.Now().Add(ttl).Unix(), 10)},
		},
		Content: string(b),
	}
	return c.publish(ev)
}

// FetchLobbies returns all lobbies announced within the last lobbyTTL.
func (c *nostrClient) FetchLobbies(timeout time.Duration) []LobbyInfo {
	ctx, cancel := context.WithTimeout(c.ctx, timeout)
	defer cancel()
	since := nostr.Timestamp(time.Now().Add(-lobbyTTL).Unix())
	filter := nostr.Filter{
		Kinds: []int{kindLobby},
		Tags:  nostr.TagMap{"t": []string{appTag}},
		Since: &since,
		Limit: 200,
	}
	latest := map[string]LobbyInfo{}
	for re := range c.pool.FetchMany(ctx, c.relays, filter) {
		ev := re.Event
		if ev == nil || ev.Tags.GetD() != lobbyDTag || len(ev.Content) > maxLobbySize || !timely(ev.CreatedAt) {
			continue
		}
		if _, known := latest[ev.PubKey]; !known && len(latest) >= maxLobbies {
			continue
		}
		if ok, err := ev.CheckSignature(); err != nil || !ok {
			continue
		}
		var info LobbyInfo
		if json.Unmarshal([]byte(ev.Content), &info) != nil {
			continue
		}
		info.ID = ev.PubKey
		info.Seen = int64(ev.CreatedAt)
		info.Name = cleanName(info.Name, 32)
		info.HostName = cleanName(info.HostName, 20)
		if !releaseFileRe.MatchString("HP2Coop-" + info.App + ".exe") {
			info.App = "" // only a plain x.y.z is shown
		}
		if !gameTagRe.MatchString(info.Game) {
			info.Game = ""
		}
		if prev, ok := latest[ev.PubKey]; ok && prev.Seen >= info.Seen {
			continue
		}
		latest[ev.PubKey] = info
	}
	out := make([]LobbyInfo, 0, len(latest))
	for _, l := range latest {
		if !l.Closed && l.Version == protoVersion {
			out = append(out, l)
		}
	}
	return out
}

func (c *nostrClient) SendSignal(to string, s Signal) error {
	s.Version = protoVersion
	plain, _ := json.Marshal(s)
	ck, err := nip44.GenerateConversationKey(to, c.sk)
	if err != nil {
		return err
	}
	ct, err := nip44.Encrypt(string(plain), ck)
	if err != nil {
		return err
	}
	ev := nostr.Event{
		Kind:      kindSignal,
		CreatedAt: nostr.Now(),
		Tags:      nostr.Tags{{"p", to}, {"t", appTag}},
		Content:   ct,
	}
	return c.publish(ev)
}

// ListenSignals delivers decrypted handshake messages addressed to us until
// ctx is cancelled. from is the sender's public key. The subscription is
// renewed every few minutes and whenever it ends: a relay that closed it
// (rate limit, restart) is otherwise never asked again.
func (c *nostrClient) ListenSignals(ctx context.Context, handle func(from string, s Signal)) {
	seen := map[string]bool{}
	for ctx.Err() == nil {
		sub, cancel := context.WithTimeout(ctx, 5*time.Minute)
		c.listenOnce(sub, seen, handle)
		cancel()
		select {
		case <-ctx.Done():
		case <-time.After(2 * time.Second):
		}
	}
}

func (c *nostrClient) listenOnce(ctx context.Context, seen map[string]bool, handle func(from string, s Signal)) {
	// a little overlap with the previous subscription; repeats are
	// filtered by seen
	since := nostr.Now() - 30
	filter := nostr.Filter{
		Kinds: []int{kindSignal},
		Tags:  nostr.TagMap{"p": []string{c.pk}},
		Since: &since,
	}
	for re := range c.pool.SubscribeMany(ctx, c.relays, filter) {
		ev := re.Event
		if ev == nil || seen[ev.ID] || len(ev.Content) > maxSignalSize || !timely(ev.CreatedAt) {
			continue
		}
		if ok, err := ev.CheckSignature(); err != nil || !ok || !ev.CheckID() {
			continue
		}
		if len(seen) >= maxSeen {
			clear(seen)
		}
		seen[ev.ID] = true
		ck, err := nip44.GenerateConversationKey(ev.PubKey, c.sk)
		if err != nil {
			continue
		}
		plain, err := nip44.Decrypt(ev.Content, ck)
		if err != nil {
			continue
		}
		var s Signal
		if json.Unmarshal([]byte(plain), &s) != nil {
			continue
		}
		handle(ev.PubKey, s)
	}
}
