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
	reasonClientMessage closeReason = "client_message"
	// reasonSlowClient: the send queue was full.
	reasonSlowClient closeReason = "slow_client"
	// reasonPingTimeout: no answer to a ping within the ping interval.
	reasonPingTimeout closeReason = "ping_timeout"
	// reasonSessionEnded: the session was signed out or ran out.
	reasonSessionEnded closeReason = "session_ended"
	// reasonShutdown: the server is stopping.
	reasonShutdown closeReason = "shutdown"
	// reasonWriteFailed: a message could not be written.
	reasonWriteFailed closeReason = "write_failed"
)

// closeCode is the WebSocket close code sent for a reason, and false when
// the connection is cut without a close handshake: the browser is gone, or
// cannot keep up and would not read the close frame either.
func closeCode(r closeReason) (websocket.StatusCode, bool) {
	switch r {
	case reasonClientMessage:
		return websocket.StatusPolicyViolation, true
	case reasonSessionEnded:
		return websocket.StatusNormalClosure, true
	case reasonShutdown:
		return websocket.StatusGoingAway, true
	}
	return 0, false
}

// closeText is the close frame's reason text: fixed, never content.
func closeText(r closeReason) string {
	switch r {
	case reasonClientMessage:
		return "no messages expected"
	case reasonSessionEnded:
		return "session ended"
	case reasonShutdown:
		return "server shutting down"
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

	send chan outgoing
	// quit is closed by stop, with reason set first.
	quit   chan struct{}
	once   sync.Once
	reason closeReason
}

// stop ends the connection for reason; the first reason wins. A slow client
// and a missed ping are cut at once, a write in progress included; the
// others are closed with a close handshake once the write in progress, if
// any, is done.
func (c *conn) stop(r closeReason) {
	c.once.Do(func() {
		c.reason = r
		close(c.quit)
		if _, handshake := closeCode(r); !handshake {
			c.abort()
		}
	})
}

// enqueue queues a message without waiting. A full queue drops the client:
// it reconnects and refetches. A session.ended that cannot be queued still
// ends the connection.
func (c *conn) enqueue(out outgoing) {
	select {
	case c.send <- out:
	default:
		if out.final {
			c.stop(reasonSessionEnded)
			return
		}
		c.stop(reasonSlowClient)
	}
}

// run serves the connection until it ends: a reader, which ends it on any
// data frame or when the browser goes; a keeper, which pings and checks the
// session; and the writer, here.
func (c *conn) run(ctx context.Context) {
	defer c.hub.wg.Done()
	defer c.abort()
	log := observability.FromContext(ctx)
	member := slog.String(observability.KeyMemberID, c.id.MemberID.String())
	start := time.Now()
	log.LogAttrs(ctx, slog.LevelInfo, "live connection opened", member)

	var wg sync.WaitGroup
	wg.Go(func() { c.read(ctx) })
	wg.Go(func() { c.keep(ctx) })
	reason := c.write(ctx)

	c.hub.remove(c)
	if code, handshake := closeCode(reason); handshake {
		_ = c.ws.Close(code, closeText(reason))
	} else {
		_ = c.ws.CloseNow()
	}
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

// write writes queued messages until the connection is stopped, and returns
// why.
func (c *conn) write(ctx context.Context) closeReason {
	for {
		select {
		case <-c.quit:
			return c.reason
		case <-ctx.Done():
			c.stop(reasonShutdown)
			return c.reason
		case out := <-c.send:
			wctx, cancel := context.WithTimeout(ctx, writeTimeout)
			err := c.ws.Write(wctx, websocket.MessageText, out.data)
			cancel()
			if err != nil {
				c.stop(reasonWriteFailed)
				return c.reason
			}
			c.hub.metrics.delivered.WithLabelValues(string(out.typ)).Inc()
			if out.final {
				c.stop(reasonSessionEnded)
				return c.reason
			}
		}
	}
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

// keep pings the browser and checks the session, each on its timer, until
// the connection stops.
func (c *conn) keep(ctx context.Context) {
	log := observability.FromContext(ctx)
	ping := time.NewTicker(c.hub.cfg.PingInterval)
	defer ping.Stop()
	check := time.NewTicker(c.hub.cfg.SessionCheckInterval)
	defer check.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-c.quit:
			return
		case <-ping.C:
			pctx, cancel := context.WithTimeout(ctx, c.hub.cfg.PingInterval)
			err := c.ws.Ping(pctx)
			cancel()
			if err != nil {
				c.stop(reasonPingTimeout)
				return
			}
		case <-check.C:
			cctx, cancel := context.WithTimeout(ctx, c.hub.cfg.SessionCheckInterval)
			err := c.hub.sessions(cctx)
			cancel()
			switch {
			case errors.Is(err, auth.ErrNotSignedIn):
				c.endSession(ctx)
				return
			case err != nil && ctx.Err() == nil:
				// The connection stays: the next check tries again.
				log.LogAttrs(ctx, slog.LevelError, "live session check failed", observability.Err(err))
			}
		}
	}
}

// endSession sends session.ended to this connection, which then closes.
func (c *conn) endSession(ctx context.Context) {
	data, err := c.hub.encode(Message{Type: TypeSessionEnded})
	if err != nil {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "live event could not be delivered",
			slog.String(keyMessageType, string(TypeSessionEnded)), observability.Err(err))
		c.stop(reasonSessionEnded)
		return
	}
	c.enqueue(outgoing{typ: TypeSessionEnded, data: data, final: true})
}
