package events

import (
	"context"
	"errors"
	"log/slog"
	"sync"
	"time"

	"github.com/coder/websocket"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// closeReason is why a connection closed. The set is fixed: it is logged.
type closeReason string

const (
	// reasonClientClosed: the browser closed the connection, or the network
	// dropped it.
	reasonClientClosed closeReason = "client_closed"
	// reasonClientMessage: the browser sent a data frame; it sends none.
	// It is cut without a close handshake: the library would first read
	// the frame's whole payload, however large it says it is.
	reasonClientMessage closeReason = "client_message"
	// reasonSlowClient: the send queue was full.
	reasonSlowClient closeReason = "slow_client"
	// reasonPingTimeout: no answer to a ping within the ping interval.
	reasonPingTimeout closeReason = "ping_timeout"
	// reasonSessionEnded: the session was signed out or ran out.
	reasonSessionEnded closeReason = "session_ended"
	// reasonShutdown: the server is stopping.
	reasonShutdown closeReason = "shutdown"
	// reasonWriteFailed: a message could not be written, most often because
	// the browser went away. Normal, so logged only as the close reason.
	reasonWriteFailed closeReason = "write_failed"
	// reasonSessionCheckFailed: the session could not be checked
	// maxCheckFailures times in a row. The browser reconnects, and the
	// handshake decides.
	reasonSessionCheckFailed closeReason = "session_check_failed"
	// reasonRemovalUnconfirmed cuts the socket so the browser reconnects
	// and checks its session without being signed out locally.
	reasonRemovalUnconfirmed closeReason = "removal_unconfirmed"
	// reasonPanic: a goroutine of the connection panicked. The connection is
	// cut and the browser reconnects.
	reasonPanic closeReason = "panic"
	// reasonCookieRefresh closes a connection that has been open for
	// cookieRefreshAfter, once its session is found valid, so the browser
	// reconnects and the handshake sends the session cookie again: a window
	// left open and untouched keeps the cookie, as the checks keep the
	// session.
	reasonCookieRefresh closeReason = "cookie_refresh"
)

// cookieRefreshAfter is how long a connection may stay open before its next
// session check closes it for the browser to reconnect. The handshake sends
// the session cookie, which the browser keeps for at most 30 days, so a
// connection of any age holds a cookie sent within this time of the check.
const cookieRefreshAfter = 24 * time.Hour

// maxCheckFailures is how many session checks in a row may fail, for a
// reason other than the session being gone, before the connection closes.
const maxCheckFailures = 3

// closeCode is the WebSocket close code sent for a reason, and false when
// the connection is cut without a close handshake: the browser is gone,
// cannot keep up and would not read the close frame either, or misbehaves.
func closeCode(r closeReason) (websocket.StatusCode, bool) {
	switch r {
	case reasonSessionEnded:
		return websocket.StatusNormalClosure, true
	case reasonShutdown:
		return websocket.StatusGoingAway, true
	case reasonSessionCheckFailed:
		return websocket.StatusInternalError, true
	case reasonCookieRefresh:
		return websocket.StatusServiceRestart, true
	}
	return 0, false
}

// closeText is the close frame's reason text: fixed, never content.
func closeText(r closeReason) string {
	switch r {
	case reasonSessionEnded:
		return "session ended"
	case reasonShutdown:
		return "server shutting down"
	case reasonSessionCheckFailed:
		return "session could not be checked"
	case reasonCookieRefresh:
		return "reconnect"
	}
	return ""
}

// outgoing is a message encoded once for every connection it goes to.
type outgoing struct {
	typ  MessageType
	data []byte
	// final: the connection closes once it is written (session.ended).
	final bool
}

// conn is one live connection.
type conn struct {
	hub *Hub
	ws  socket
	id  auth.Identity
	res *Reservation
	// abort cancels the connection's context: it cuts a write in progress
	// and stops the reader and the keeper.
	abort context.CancelFunc

	// opened is when the handshake was answered, which is when the session
	// cookie was last sent to this browser.
	opened time.Time

	send     chan outgoing
	terminal chan outgoing
	revoking chan struct{}
	// Guarded by hub.mu. A paused socket that lost a message must refetch
	// after rollback, but still gets the terminal frame if removal commits.
	overflowed bool
	// quit is closed by stop, with reason set first.
	quit   chan struct{}
	once   sync.Once
	reason closeReason
}

// stop ends the connection for reason; the first reason wins. The
// connection leaves the registry and gives its places back here, at once,
// whatever its close will wait for. A slow client, a missed ping, a failed
// write and a data frame are cut at once, a write in progress included; the
// others are closed with a close handshake once the write in progress, if
// any, is done. It is never called with the hub's lock held.
func (c *conn) stop(r closeReason) {
	c.once.Do(func() {
		c.reason = r
		close(c.quit)
		c.hub.remove(c)
		if _, handshake := closeCode(r); !handshake {
			c.abort()
		}
	})
}

// shutdown stops the connection because the hub is stopping, and cuts it
// if it has not closed within the hub's grace: neither the write in
// progress nor the close handshake may hold the shutdown back longer. It
// applies whatever reason stopped the connection first.
func (c *conn) shutdown(ctx context.Context) {
	c.stop(reasonShutdown)
	time.AfterFunc(c.hub.grace, func() { observability.Guard(ctx, c.cut) })
}

// guard runs one of the connection's goroutines, or a part of one: a panic in
// f ends this connection alone.
func (c *conn) guard(ctx context.Context, f func()) {
	if observability.Guard(ctx, f) {
		observability.Guard(ctx, func() {
			c.stop(reasonPanic)
			c.cut()
		})
	}
}

// cut ends the connection at once, whatever it is waiting for: its context
// (a write, a read, a ping, a session check) and its TCP connection (a close
// handshake). Safe to call more than once, and after the connection ended.
func (c *conn) cut() {
	c.abort()
	_ = c.ws.Cut()
}

// enqueue queues ordinary work without waiting. The writer checks delivery
// again because revocation can win after audience selection.
func (c *conn) enqueue(out outgoing) {
	if c.queue(out) {
		c.stop(reasonSlowClient)
	}
}

// queue is enqueue under the hub lock. It reports that the client is too
// slow and is to be dropped.
func (c *conn) queue(out outgoing) (tooSlow bool) {
	c.hub.mu.Lock()
	defer c.hub.mu.Unlock()
	if c.res.revoked != "" || c.res.released {
		return false
	}
	select {
	case c.send <- out:
		return false
	default:
	}
	if c.hub.pauses[ToMember(c.id.HouseholdID, c.id.MemberID)] != nil {
		c.overflowed = true
		return false
	}
	return true
}

// discardQueuedWrites runs after stop releases the reservation, so even a
// publisher that already selected this connection cannot add another event.
func (c *conn) discardQueuedWrites() {
	for {
		select {
		case <-c.send:
		default:
			return
		}
	}
}

// enqueueTerminal bypasses the ordinary backlog. The first revoker owns
// the terminal frame and the connection ends even if the writer is busy.
func (c *conn) enqueueTerminal(ctx context.Context, out outgoing) {
	c.terminal <- out
	time.AfterFunc(c.hub.grace, func() { c.guard(ctx, func() { c.stop(reasonSessionEnded) }) })
}

// run serves the connection until it ends: a reader, which ends it on any
// data frame or when the browser goes; a pinger; a session checker; and the
// writer, here.
//
// No wait on the browser is unbounded, and none holds a place. The
// connection's places (the member's and the instance's) are given back the
// moment it is decided to end (stop), before anything waits on the
// browser. A write waits writeTimeout at most, session.ended the hub's
// grace; a ping waits one ping interval, a session check checkTimeout. A
// close handshake is cut if the browser has not answered within the grace;
// a misbehaving, slow or vanished browser gets no close handshake at all.
// On shutdown the write in progress and the close handshake together get the
// grace, after which the connection is cut; a connection already decided to
// end just before the shutdown, while a write was in progress, may take up to
// writeTimeout plus the grace.
func (c *conn) run(ctx context.Context) {
	defer c.hub.wg.Done()
	defer c.abort()
	log := observability.FromContext(ctx)
	member := slog.String(observability.KeyMemberID, c.id.MemberID.String())
	start := time.Now()
	log.LogAttrs(ctx, slog.LevelInfo, "live connection opened", member)

	var wg sync.WaitGroup
	wg.Go(func() { c.guard(ctx, func() { c.read(ctx) }) })
	wg.Go(func() { c.guard(ctx, func() { c.pings(ctx) }) })
	wg.Go(func() { c.guard(ctx, func() { c.checks(ctx) }) })
	c.guard(ctx, func() { c.write(ctx) })
	// The writer returns once the connection is stopped, and a panic stops it.
	<-c.quit
	reason := c.reason

	// Stopped, so out of the registry and its places free: a shutdown no
	// longer finds it, and the close bounds itself.
	c.guard(ctx, func() {
		if code, handshake := closeCode(reason); handshake {
			closeWithin(ctx, c.ws, c.hub.grace, code, closeText(reason))
		} else {
			_ = c.ws.CloseNow()
		}
	})
	c.abort()
	wg.Wait()

	if reason == reasonSlowClient {
		log.LogAttrs(ctx, slog.LevelWarn, "live client too slow: dropped", member, slog.Int(keyQueue, cap(c.send)))
	}
	log.LogAttrs(ctx, slog.LevelInfo, "live connection closed", member,
		observability.DurationMS(time.Since(start)), slog.String(keyCloseReason, string(reason)))
}

// keyQueue is the log key of the send queue's size.
const keyQueue = "queue"

// write writes queued messages until the connection is stopped. Once stopped
// it starts no other write, whatever is still queued.
func (c *conn) write(ctx context.Context) {
	for {
		var out outgoing
		select {
		case out = <-c.terminal:
		default:
			select {
			case <-c.quit:
				return
			case <-ctx.Done():
				c.stop(reasonShutdown)
				return
			case out = <-c.terminal:
			case out = <-c.send:
			}
		}
		// A stop and a queued message may both be ready: the stop wins.
		select {
		case <-c.quit:
			return
		default:
		}
		if !out.final && !c.beginWrite(ctx) {
			continue
		}
		if err := c.writeOne(ctx, out); err != nil {
			c.stop(reasonWriteFailed)
			return
		}
		c.hub.metrics.delivered.WithLabelValues(string(out.typ)).Inc()
		if out.final {
			c.stop(reasonSessionEnded)
			return
		}
	}
}

// writeOne writes one message. An ordinary write that beginWrite registered
// is taken off the register however it ends.
func (c *conn) writeOne(ctx context.Context, out outgoing) error {
	timeout := writeTimeout
	if out.final {
		timeout = c.hub.grace
	} else {
		defer c.finishWrite()
	}
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	return c.ws.Write(ctx, websocket.MessageText, out.data)
}

// read waits for a frame from the browser. Control frames (pongs, the
// close) are handled by the library inside Reader; a data frame stops the
// connection. Reading also ends when the browser goes.
func (c *conn) read(ctx context.Context) {
	_, _, err := c.ws.Reader(ctx)
	if err == nil {
		c.stop(reasonClientMessage)
		return
	}
	c.stop(reasonClientClosed)
}

// pings pings the browser on its timer until the connection stops; one
// that does not answer within the ping interval is cut.
func (c *conn) pings(ctx context.Context) {
	ticks, stopTicks := c.hub.cfg.PingTicker(c.hub.cfg.PingInterval)
	defer stopTicks()
	for {
		select {
		case <-ctx.Done():
			return
		case <-c.quit:
			return
		case <-ticks:
			pctx, cancel := context.WithTimeout(ctx, c.hub.cfg.PingInterval)
			err := c.ws.Ping(pctx)
			cancel()
			if err != nil {
				c.stop(reasonPingTimeout)
				return
			}
		}
	}
}

// checks checks the session on its timer until the connection stops. A
// session that is gone ends the connection with session.ended. A check that
// fails otherwise, or takes longer than checkTimeout, is tried again at the
// next tick; maxCheckFailures in a row close the connection without
// session.ended, so the browser reconnects and the handshake decides. A run
// of failures is logged once, at Error; a success starts the count again.
func (c *conn) checks(ctx context.Context) {
	log := observability.FromContext(ctx)
	ticks, stopTicks := c.hub.cfg.CheckTicker(c.hub.cfg.SessionCheckInterval)
	defer stopTicks()
	timeout := checkTimeout(c.hub.cfg.SessionCheckInterval)
	failures := 0
	for {
		select {
		case <-ctx.Done():
			return
		case <-c.quit:
			return
		case <-ticks:
			// The age is read before the check: the session is looked at
			// no earlier than this.
			age := c.hub.now().Sub(c.opened)
			cctx, cancel := context.WithTimeout(ctx, timeout)
			err := c.hub.sessions(cctx)
			cancel()

			switch {
			case errors.Is(err, auth.ErrNotSignedIn):
				c.endSession(ctx)
				return
			case err == nil:
				failures = 0
				if age >= cookieRefreshAfter {
					c.stop(reasonCookieRefresh)
					return
				}
			case ctx.Err() == nil:
				failures++
				if failures == 1 {
					log.LogAttrs(ctx, slog.LevelError, "live session check failed", observability.Err(err))
				}
				if failures >= maxCheckFailures {
					c.stop(reasonSessionCheckFailed)
					return
				}
			}
		}
	}
}

// endSession sends session.ended to this connection, which then closes.
func (c *conn) endSession(ctx context.Context) {
	if !c.revoke() {
		return
	}

	data, err := c.hub.encode(Message{Type: TypeSessionEnded})
	if err != nil {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "live event could not be delivered",
			slog.String(keyMessageType, string(TypeSessionEnded)), observability.Err(err))
		c.stop(reasonSessionEnded)
		return
	}
	c.enqueueTerminal(ctx, outgoing{typ: TypeSessionEnded, data: data, final: true})
}

// revoke marks the connection's session as ended, unless it already is or the
// connection has ended.
func (c *conn) revoke() bool {
	c.hub.mu.Lock()
	defer c.hub.mu.Unlock()
	if c.res.revoked != "" || c.res.released {
		return false
	}
	c.markRevoked()
	return true
}
