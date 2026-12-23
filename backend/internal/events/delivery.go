package events

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// Bound the time a removal holds database locks waiting on a browser.
const memberWriteDrainGrace = 200 * time.Millisecond

type deliveryPause struct {
	resumed chan struct{}
	users   int
}

// PauseMemberDelivery prevents ordinary writes and activation for this
// member, then waits for writes already in progress. The caller must keep
// the pause through commit or rollback. After commit it publishes
// session.ended before finishing. Pass disconnect to finish if the outcome
// is unknown, so the browser reconnects and checks its session again.
func (h *Hub) PauseMemberDelivery(ctx context.Context, householdID, memberID uuid.UUID) (func(disconnect bool), error) {
	to := ToMember(householdID, memberID)
	h.mu.Lock()
	pause := h.pauses[to]
	if pause == nil {
		pause = &deliveryPause{resumed: make(chan struct{})}
		h.pauses[to] = pause
	}
	pause.users++
	inFlight := make(map[*conn]chan struct{})
	for c, done := range h.writes {
		if to.matches(c.id) {
			inFlight[c] = done
		}
	}
	h.mu.Unlock()

	finish := func(disconnect bool) {
		if disconnect {
			h.disconnectPausedMember(to)
		}
		h.mu.Lock()
		defer h.mu.Unlock()
		if disconnect {
			// Include reservations made while the active sockets were
			// closing. Cancellation precedes reopening the gate.
			if hc := h.households[householdID]; hc != nil {
				for res := range hc.pending {
					if to.matches(res.id) {
						res.revoke(reasonRemovalUnconfirmed)
					}
				}
			}
		}
		pause.users--
		if pause.users == 0 {
			delete(h.pauses, to)
			close(pause.resumed)
		}
	}
	err := drainMemberWrites(ctx, inFlight)
	return finish, err
}

func (h *Hub) disconnectPausedMember(to Audience) {
	h.mu.Lock()
	var active []*conn
	if hc := h.households[to.household]; hc != nil {
		for c := range hc.conns {
			if to.matches(c.id) {
				active = append(active, c)
			}
		}
	}
	h.mu.Unlock()
	// No new connection can activate while the pause is held. Stop
	// outside the lock, since stop removes the socket from the registry.
	for _, c := range active {
		c.stop(reasonRemovalUnconfirmed)
		c.cut()
		c.discardQueuedWrites()
	}
}

func drainMemberWrites(ctx context.Context, inFlight map[*conn]chan struct{}) error {
	grace, cancel := context.WithTimeout(ctx, memberWriteDrainGrace)
	defer cancel()
	for c, done := range inFlight {
		select {
		case <-done:
			delete(inFlight, c)
		case <-grace.Done():
		}
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	for c, done := range inFlight {
		select {
		case <-done:
			delete(inFlight, c)
		default:
			c.stop(reasonSlowClient)
			c.cut()
		}
	}
	verify, cancel := context.WithTimeout(ctx, memberWriteDrainGrace)
	defer cancel()
	for _, done := range inFlight {
		select {
		case <-done:
		case <-verify.Done():
			// The caller rolls back while the gate is still closed.
			return verify.Err()
		}
	}
	return ctx.Err()
}

// beginWrite checks delivery permission immediately before an ordinary
// write. It registers the write under the same lock that pauses delivery,
// so the removal either waits for it or prevents it from starting.
func (c *conn) beginWrite(ctx context.Context) bool {
	for {
		allowed, tooSlow, pause := c.tryBeginWrite()
		if tooSlow {
			c.stop(reasonSlowClient)
		}
		if pause == nil {
			return allowed
		}
		select {
		case <-pause.resumed:
		case <-c.revoking:
		case <-c.quit:
		case <-ctx.Done():
			return false
		}
	}
}

// tryBeginWrite is one try of beginWrite, under the hub lock. A pause means:
// wait and try again.
func (c *conn) tryBeginWrite() (allowed, tooSlow bool, pause *deliveryPause) {
	h := c.hub
	h.mu.Lock()
	defer h.mu.Unlock()
	select {
	case <-c.quit:
		return false, false, nil
	default:
	}
	if c.res.revoked != "" || h.stopped {
		return false, false, nil
	}
	if pause := h.pauses[ToMember(c.id.HouseholdID, c.id.MemberID)]; pause != nil {
		return false, false, pause
	}
	if c.overflowed {
		return false, true, nil
	}
	h.writes[c] = make(chan struct{})
	return true, false, nil
}

func (c *conn) finishWrite() {
	h := c.hub
	h.mu.Lock()
	defer h.mu.Unlock()
	close(h.writes[c])
	delete(h.writes, c)
}

// markRevoked is called under the hub lock. It wakes a writer waiting on
// a pause and prevents ordinary writes while the terminal frame is encoded.
func (c *conn) markRevoked() {
	c.res.revoked = reasonSessionEnded
	close(c.revoking)
}
