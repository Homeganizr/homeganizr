package blob

import (
	"context"
	"sync/atomic"
	"time"
)

const (
	// checkTime is how long a check may take.
	checkTime = 45 * time.Second
	// checkAgain is how long a failed check speaks for the writes that follow.
	checkAgain = time.Second
)

// Checked is a store that keeps no file before its Check has passed once. A
// server may start while its store does not answer: the first file that comes
// once it does must not go to a bucket anyone can read.
type Checked struct {
	Store
	passed atomic.Bool
	// checking holds the last failure; whoever has it may check.
	checking chan failedCheck
}

type failedCheck struct {
	err error
	at  time.Time
}

func NewChecked(store Store) *Checked {
	c := &Checked{Store: store, checking: make(chan failedCheck, 1)}
	c.checking <- failedCheck{}
	return c
}

// Check checks the store, whatever a check said before.
func (c *Checked) Check(ctx context.Context) error {
	err := c.Store.Check(ctx)
	c.passed.Store(err == nil)
	return err
}

// Put checks the store first when no check has passed yet, one at a time, and
// returns why it failed.
func (c *Checked) Put(ctx context.Context, name string, content []byte) error {
	if !c.passed.Load() {
		if err := c.checkOnce(ctx); err != nil {
			return err
		}
	}
	return c.Store.Put(ctx, name, content)
}

func (c *Checked) checkOnce(ctx context.Context) error {
	var last failedCheck
	select {
	case last = <-c.checking:
	case <-ctx.Done():
		return ctx.Err()
	}
	defer func() { c.checking <- last }()
	if c.passed.Load() {
		return nil
	}
	if last.err != nil && time.Since(last.at) < checkAgain {
		return last.err
	}
	// It goes to its end even when the request does not: it removes what it
	// wrote.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), checkTime)
	defer cancel()
	last = failedCheck{c.Check(ctx), time.Now()}
	return last.err
}
