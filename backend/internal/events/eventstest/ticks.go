// Package eventstest helps tests drive the live hub's timers.
package eventstest

import (
	"sync"
	"testing"
	"time"
)

// Ticks stands for the tickers of the connections' session checks: each
// connection gets its own, and Tick makes all of them tick once. Its Ticker
// method is an events.TickerFunc.
type Ticks struct {
	mu      sync.Mutex
	tickers map[*ticker]struct{}
}

type ticker struct {
	c       chan time.Time
	stopped chan struct{}
	once    sync.Once
}

// NewTicks returns tickers that tick only when told to.
func NewTicks() *Ticks {
	return &Ticks{tickers: map[*ticker]struct{}{}}
}

// Ticker starts a ticker, whatever the period: it ticks on Tick.
func (k *Ticks) Ticker(time.Duration) (<-chan time.Time, func()) {
	tk := &ticker{c: make(chan time.Time), stopped: make(chan struct{})}
	k.mu.Lock()
	k.tickers[tk] = struct{}{}
	k.mu.Unlock()
	return tk.c, func() {
		tk.once.Do(func() { close(tk.stopped) })
		k.mu.Lock()
		delete(k.tickers, tk)
		k.mu.Unlock()
	}
}

// Wait waits until at least n tickers run: a connection starts its ticker
// shortly after it opens. It fails the test after 5 seconds.
func (k *Ticks) Wait(t *testing.T, n int) {
	t.Helper()
	deadline := time.Now().Add(5 * time.Second)
	for {
		k.mu.Lock()
		running := len(k.tickers)
		k.mu.Unlock()
		if running >= n {
			return
		}
		if time.Now().After(deadline) {
			t.Fatalf("%d tickers run, not %d", running, n)
		}
		time.Sleep(time.Millisecond)
	}
}

// Tick makes every running ticker tick once, and returns once each tick has
// been taken, that is once the previous tick's work is done; a ticker
// stopped meanwhile is skipped. It fails the test when a tick is not taken
// within 5 seconds.
func (k *Ticks) Tick(t *testing.T) {
	t.Helper()
	k.mu.Lock()
	tickers := make([]*ticker, 0, len(k.tickers))
	for tk := range k.tickers {
		tickers = append(tickers, tk)
	}
	k.mu.Unlock()
	for _, tk := range tickers {
		select {
		case tk.c <- time.Now():
		case <-tk.stopped:
		case <-time.After(5 * time.Second):
			t.Fatal("a ticker did not take its tick")
		}
	}
}
