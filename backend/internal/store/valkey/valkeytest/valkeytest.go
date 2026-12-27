// Package valkeytest gives tests a part of a real Valkey of their own, and a
// way to it that they can cut.
package valkeytest

import (
	"context"
	"fmt"
	"io"
	"math/rand/v2"
	"net"
	"net/url"
	"os"
	"sync"
	"testing"
	"time"

	driver "github.com/valkey-io/valkey-go"

	"github.com/homeganizr/homeganizr/backend/internal/store/valkey"
)

// EnvURL names the Valkey the tests use: the compose stack's, where each test
// writes under a prefix of its own.
const EnvURL = "HOMEGANIZR_VALKEY_URL"

// Space is a part of Valkey that is the test's own, removed when it ends.
type Space struct {
	Client driver.Client
	opt    valkey.Options
	url    *url.URL
}

// New returns a space. Without a Valkey the test is skipped, or fails in CI.
func New(t testing.TB) Space {
	t.Helper()
	raw := os.Getenv(EnvURL)
	if raw == "" {
		unavailable(t, "%s is not set: run mise run db:up", EnvURL)
	}
	u, err := url.Parse(raw)
	if err != nil {
		t.Fatalf("%s cannot be read", EnvURL)
	}
	opt := driver.MustParseURL(raw)
	opt.ForceSingleClient, opt.DisableCache = true, true
	client, err := driver.NewClient(opt)
	if err != nil {
		unavailable(t, "valkey does not answer (run mise run db:up): %v", err)
	}
	s := Space{Client: client, url: u, opt: valkey.Options{
		Prefix: fmt.Sprintf("homeganizr:test:%016x:", rand.Uint64()), //nolint:gosec // a name, not a secret
		// The tests are about the counts, not about how fast a busy machine is.
		Timeout: 10 * time.Second, RetryEvery: 20 * time.Millisecond,
	}}
	t.Cleanup(func() {
		for _, key := range s.Keys(t) {
			client.Do(context.WithoutCancel(t.Context()), client.B().Del().Key(key).Build())
		}
		client.Close()
	})
	return s
}

func unavailable(t testing.TB, format string, args ...any) {
	t.Helper()
	if os.Getenv("CI") == "true" {
		t.Fatalf(format, args...)
	}
	t.Skipf(format, args...)
}

// Keys are the keys in the space.
func (s Space) Keys(t testing.TB) []string {
	t.Helper()
	keys, err := s.Client.Do(context.WithoutCancel(t.Context()), s.Client.B().Keys().Pattern(s.opt.Prefix+"*").Build()).AsStrSlice()
	if err != nil {
		t.Fatal(err)
	}
	return keys
}

// Open returns the limits kept in the space, as one more server process would
// open them. change, when given, changes the options.
func (s Space) Open(ctx context.Context, t testing.TB, change ...func(*valkey.Options)) *valkey.Limits {
	t.Helper()
	return s.open(ctx, t, s.url.String(), change)
}

func (s Space) open(ctx context.Context, t testing.TB, at string, change []func(*valkey.Options)) *valkey.Limits {
	t.Helper()
	opt := s.opt
	for _, c := range change {
		c(&opt)
	}
	l, err := valkey.Open(ctx, at, opt)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(l.Close)
	return l
}

// Way is a way to Valkey that a test can cut and mend.
type Way struct {
	space  Space
	addr   string
	target string

	mu    sync.Mutex
	state state
	conns map[net.Conn]struct{}
}

type state int

const (
	open state = iota
	cut
	silent
)

// Way opens one.
func (s Space) Way(t testing.TB) *Way {
	t.Helper()
	var lc net.ListenConfig
	ln, err := lc.Listen(t.Context(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	w := &Way{space: s, addr: ln.Addr().String(), target: s.url.Host, conns: map[net.Conn]struct{}{}}
	ctx := context.WithoutCancel(t.Context())
	go func() {
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			go w.carry(ctx, conn)
		}
	}()
	t.Cleanup(func() {
		_ = ln.Close()
		w.set(cut)
	})
	return w
}

// Open is Space.Open through the way.
func (w *Way) Open(ctx context.Context, t testing.TB, change ...func(*valkey.Options)) *valkey.Limits {
	t.Helper()
	at := *w.space.url
	at.Host = w.addr
	return w.space.open(ctx, t, at.String(), change)
}

// Cut ends every connection and refuses new ones: Valkey is down.
func (w *Way) Cut() { w.set(cut) }

// Silence ends every connection, and takes new ones without a word: Valkey
// hangs.
func (w *Way) Silence() { w.set(silent) }

// Mend lets connections through again.
func (w *Way) Mend() { w.set(open) }

func (w *Way) set(s state) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.state = s
	for conn := range w.conns {
		_ = conn.Close()
	}
	clear(w.conns)
}

// keep notes a connection to close later, unless the way has changed.
func (w *Way) keep(conn net.Conn, during state) bool {
	w.mu.Lock()
	defer w.mu.Unlock()
	if w.state != during {
		return false
	}
	w.conns[conn] = struct{}{}
	return true
}

func (w *Way) carry(ctx context.Context, from net.Conn) {
	w.mu.Lock()
	now := w.state
	w.mu.Unlock()
	if now == cut || !w.keep(from, now) {
		_ = from.Close()
		return
	}
	if now == silent {
		return
	}
	var d net.Dialer
	to, err := d.DialContext(ctx, "tcp", w.target)
	if err != nil {
		_ = from.Close()
		return
	}
	if !w.keep(to, now) {
		_, _ = from.Close(), to.Close()
		return
	}
	go func() {
		_, _ = io.Copy(to, from)
		_, _ = from.Close(), to.Close()
	}()
	_, _ = io.Copy(from, to)
	_, _ = from.Close(), to.Close()
}
