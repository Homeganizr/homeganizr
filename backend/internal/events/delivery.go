package events

import (
	"context"

	"github.com/google/uuid"
)

type deliveryPause struct {
	resumed chan struct{}
	users   int
}

// PauseMemberDelivery prevents ordinary writes and activation for this
// member, then waits for writes already in progress. The caller must keep
// the pause through commit or rollback. After commit it publishes
// session.ended before resuming; after rollback normal delivery continues.
func (h *Hub) PauseMemberDelivery(ctx context.Context, householdID, memberID uuid.UUID) (func(), error) {
	to := ToMember(householdID, memberID)
	h.mu.Lock()
	pause := h.pauses[to]
	if pause == nil {
		pause = &deliveryPause{resumed: make(chan struct{})}
		h.pauses[to] = pause
	}
	pause.users++
	var inFlight []<-chan struct{}
	for c, done := range h.writes {
		if to.matches(c.id) {
			inFlight = append(inFlight, done)
		}
	}
	h.mu.Unlock()

	resume := func() {
		h.mu.Lock()
		defer h.mu.Unlock()
		pause.users--
		if pause.users == 0 {
			delete(h.pauses, to)
			close(pause.resumed)
		}
	}
	for _, done := range inFlight {
		select {
		case <-done:
		case <-ctx.Done():
			// Leave the gate in place until the caller has rolled back.
			return resume, ctx.Err()
		}
	}
	return resume, ctx.Err()
}

// beginWrite checks delivery permission immediately before an ordinary
// write. It registers the write under the same lock that pauses delivery,
// so the removal either waits for it or prevents it from starting.
func (c *conn) beginWrite(ctx context.Context) bool {
	h := c.hub
	to := ToMember(c.id.HouseholdID, c.id.MemberID)
	for {
		h.mu.Lock()
		select {
		case <-c.quit:
			h.mu.Unlock()
			return false
		default:
		}
		if c.res.revoked != "" || h.stopped {
			h.mu.Unlock()
			return false
		}
		if pause := h.pauses[to]; pause != nil {
			h.mu.Unlock()
			select {
			case <-pause.resumed:
			case <-c.revoking:
			case <-c.quit:
			case <-ctx.Done():
				return false
			}
			continue
		}
		if c.overflowed {
			h.mu.Unlock()
			c.stop(reasonSlowClient)
			return false
		}
		h.writes[c] = make(chan struct{})
		h.mu.Unlock()
		return true
	}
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
