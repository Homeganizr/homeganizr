package events

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"sync"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"
	"github.com/prometheus/client_golang/prometheus"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Why a connection is refused before it opens.
var (
	// ErrTooManyConnections: the member already holds
	// Config.MaxConnectionsPerMember connections.
	ErrTooManyConnections = errors.New("the member holds the most live connections allowed")
	// ErrFull: the instance holds Config.MaxConnections connections.
	ErrFull = errors.New("the instance holds the most live connections allowed")
	// ErrStopped: the hub is shutting down.
	ErrStopped = errors.New("the live hub is shutting down")
	// ErrRecheck: the reservation was cancelled with an unconfirmed removal.
	ErrRecheck = errors.New("the live reservation needs a fresh session check")
)

// Fixed limits of a connection.
const (
	// defaultSendQueue messages may wait for a connection; one more and the
	// client is dropped as too slow.
	defaultSendQueue = 16
	// writeTimeout bounds the writing of one message.
	writeTimeout = 10 * time.Second
	// readLimit is the largest frame read from the browser, which sends no
	// application message at all.
	readLimit = 512
	// shutdownGrace bounds every wait on the browser once a connection is
	// ending: a close handshake is cut when the browser has not answered
	// within it, and once the hub stops, the write in progress and the
	// close handshake together get this much. A client that reads nothing
	// and answers nothing holds a connection, and the shutdown, back by
	// this much at most.
	shutdownGrace = 2 * time.Second
	// maxCheckTimeout bounds one session check; a check also gets at most
	// half the check interval.
	maxCheckTimeout = 10 * time.Second
	// fullWarnEvery is how often, at most, refusals at the instance's
	// limit are logged; each line counts the refusals since the last.
	fullWarnEvery = time.Minute
)

// Log keys of the hub's lines.
const (
	keyMessageType  = "message_type"
	keyAudience     = "audience"
	keyAudienceSize = "audience_size"
	keyCloseReason  = "close_reason"
	keyConnections  = "connections"
	keyLimit        = "limit"
)

// SessionChecker tells whether the session a connection was opened with is
// still on: nil if it is, auth.ErrNotSignedIn when it is gone or over, any
// other error when that cannot be told. ctx carries the connection's
// identity (auth.From). An open connection is a use of the session: the
// checker renews it as a request does, so a window left open stays signed in.
type SessionChecker func(ctx context.Context) error

// Config is what the operator decides (live.* settings), and the version
// sent in hello.
type Config struct {
	// Version is the server's version, sent in every hello.
	Version string
	// MaxConnectionsPerMember is how many connections one member may hold.
	MaxConnectionsPerMember int
	// MaxConnections is how many connections the instance holds, all
	// households together.
	MaxConnections int
	// PingInterval is how often a connection is pinged; one that does not
	// answer within it is dropped.
	PingInterval time.Duration
	// SessionCheckInterval is how often a connection checks its session.
	SessionCheckInterval time.Duration
	// SendQueue is how many messages may wait for one connection; zero is
	// the default (16).
	SendQueue int
	// CheckTicker starts the ticker of a connection's session checks; nil
	// is a real ticker of SessionCheckInterval. Tests set it to run the
	// checks when they choose, instead of on real time.
	CheckTicker TickerFunc
	// PingTicker starts the ticker of a connection's pings; nil is a real
	// ticker of PingInterval. A ping still waits PingInterval for its
	// answer. Tests set it to ping when they choose.
	PingTicker TickerFunc
	// Now is the clock that tells how long a connection has been open; nil
	// is time.Now. Tests and the app stack set the application's clock.
	Now func() time.Time
}

// TickerFunc starts a ticker of period d and returns its channel and the
// function that stops it.
type TickerFunc func(d time.Duration) (<-chan time.Time, func())

// realTicker is a time.Ticker.
func realTicker(d time.Duration) (<-chan time.Time, func()) {
	t := time.NewTicker(d)
	return t.C, t.Stop
}

// checkTimeout is how long one session check may take: half the interval,
// at most maxCheckTimeout. It does not depend on the ping, which runs on its
// own.
func checkTimeout(interval time.Duration) time.Duration {
	return min(interval/2, maxCheckTimeout)
}

// Hub holds the live connections, keyed by household first, and delivers
// published messages to them.
type Hub struct {
	cfg      Config
	encode   Encoder
	sessions SessionChecker
	metrics  hubMetrics

	// now and grace are time.Now and shutdownGrace, except in tests.
	now   func() time.Time
	grace time.Duration

	mu         sync.Mutex
	households map[uuid.UUID]*householdConns
	pauses     map[Audience]*deliveryPause
	// Include writes on sockets that have already left the registry.
	writes map[*conn]chan struct{}
	// total counts every connection, reserved ones included.
	total   int
	stopped bool
	wg      sync.WaitGroup
	// fullRefused counts the refusals at the instance's limit not logged
	// yet; fullWarned is when the last were.
	fullRefused int
	fullWarned  time.Time
}

var _ Publisher = (*Hub)(nil)

// householdConns is one household's part of the registry.
type householdConns struct {
	// members counts each member's connections, reserved ones included.
	members map[uuid.UUID]int
	// Pending reservations can be revoked but cannot receive broadcasts.
	pending map[*Reservation]struct{}
	conns   map[*conn]struct{}
}

// hubMetrics are the hub's collectors. They are never labelled by household.
type hubMetrics struct {
	connections prometheus.Gauge
	delivered   *prometheus.CounterVec
}

// NewHub returns a hub; Run must run for it to deliver and to stop. Its
// collectors are registered on reg.
func NewHub(cfg Config, encode Encoder, sessions SessionChecker, reg prometheus.Registerer) (*Hub, error) {
	if cfg.MaxConnectionsPerMember <= 0 || cfg.MaxConnections <= 0 || cfg.PingInterval <= 0 || cfg.SessionCheckInterval <= 0 {
		return nil, errors.New("live hub: the connection limits and the intervals must be positive")
	}
	if encode == nil || sessions == nil {
		return nil, errors.New("live hub: an encoder and a session checker are required")
	}
	if cfg.SendQueue <= 0 {
		cfg.SendQueue = defaultSendQueue
	}
	if cfg.Now == nil {
		cfg.Now = time.Now
	}
	if cfg.CheckTicker == nil {
		cfg.CheckTicker = realTicker
	}
	if cfg.PingTicker == nil {
		cfg.PingTicker = realTicker
	}
	m := hubMetrics{
		connections: prometheus.NewGauge(prometheus.GaugeOpts{
			Name: "homeganizr_live_connections",
			Help: "Live WebSocket connections open.",
		}),
		delivered: prometheus.NewCounterVec(prometheus.CounterOpts{
			Name: "homeganizr_live_events_delivered_total",
			Help: "Messages written to live WebSocket connections, by message type.",
		}, []string{"type"}),
	}
	for _, c := range []prometheus.Collector{m.connections, m.delivered} {
		if err := reg.Register(c); err != nil {
			return nil, fmt.Errorf("live hub metrics: %w", err)
		}
	}
	for _, t := range messageTypes {
		m.delivered.WithLabelValues(string(t))
	}
	return &Hub{
		cfg: cfg, encode: encode, sessions: sessions, metrics: m,
		now: cfg.Now, grace: shutdownGrace, households: map[uuid.UUID]*householdConns{},
		pauses: map[Audience]*deliveryPause{}, writes: map[*conn]chan struct{}{},
	}, nil
}

// Run keeps the hub open until ctx is cancelled, then closes every
// connection with the "going away" code and returns once they are all
// closed. The write in progress and the close together get shutdownGrace,
// after which the connection is cut. A connection already decided to end
// just before the shutdown, while a write was in progress, is no longer in
// the registry and holds no place; the shutdown waits for it at most
// writeTimeout plus shutdownGrace. No connection opens after that.
func (h *Hub) Run(ctx context.Context) {
	log := observability.FromContext(ctx)
	log.LogAttrs(ctx, slog.LevelDebug, "live hub started")
	<-ctx.Done()
	open, pending := h.stopAll()
	for _, c := range open {
		c.shutdown(ctx)
	}
	h.wg.Wait()
	log.LogAttrs(ctx, slog.LevelInfo, "live connections closed", slog.Int(keyConnections, len(open)+pending))
}

// stopAll stops the hub: it revokes the pending reservations, returning how
// many had begun to upgrade, and returns the open connections.
func (h *Hub) stopAll() (open []*conn, pending int) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.stopped = true
	for _, hc := range h.households {
		for res := range hc.pending {
			if res.cancel != nil {
				pending++
			}
			res.revoke(reasonShutdown)
		}
		for c := range hc.conns {
			open = append(open, c)
		}
	}
	return open, pending
}

// Reservation is a place a member holds for a connection about to open. It
// counts toward the member's limit from Reserve on.
type Reservation struct {
	hub *Hub
	id  auth.Identity
	// Guarded by hub.mu.
	released bool
	revoked  closeReason
	cancel   context.CancelFunc
}

// Reserve takes a place for a connection of id's member, or refuses with
// ErrTooManyConnections, ErrFull or ErrStopped. Refusals at the instance's
// limit are logged here, at most once every fullWarnEvery with their count,
// so that a flood of them does not flood the log.
func (h *Hub) Reserve(ctx context.Context, id auth.Identity) (*Reservation, error) {
	h.mu.Lock()
	if h.stopped {
		h.mu.Unlock()
		return nil, ErrStopped
	}
	hc := h.households[id.HouseholdID]
	if hc != nil && hc.members[id.MemberID] >= h.cfg.MaxConnectionsPerMember {
		h.mu.Unlock()
		return nil, ErrTooManyConnections
	}
	if h.total >= h.cfg.MaxConnections {
		h.fullRefused++
		refused, warn := h.fullRefused, false
		if now := h.now(); h.fullWarned.IsZero() || now.Sub(h.fullWarned) >= fullWarnEvery {
			warn, h.fullWarned, h.fullRefused = true, now, 0
		}
		h.mu.Unlock()
		if warn {
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "live connections at the instance limit: refused",
				slog.Int(observability.KeyCount, refused), slog.Int(keyLimit, h.cfg.MaxConnections))
		}
		return nil, ErrFull
	}
	if hc == nil {
		hc = &householdConns{
			members: map[uuid.UUID]int{}, pending: map[*Reservation]struct{}{}, conns: map[*conn]struct{}{},
		}
		h.households[id.HouseholdID] = hc
	}
	res := &Reservation{hub: h, id: id}
	hc.pending[res] = struct{}{}
	hc.members[id.MemberID]++
	h.total++
	h.mu.Unlock()
	return res, nil
}

// Release gives the place back. It is safe to call more than once, and
// after the connection it was for has closed.
func (r *Reservation) Release() {
	h := r.hub
	h.mu.Lock()
	defer h.mu.Unlock()
	r.release()
}

// release gives the place back under the hub lock.
func (r *Reservation) release() {
	if r.released {
		return
	}
	r.released = true
	h := r.hub
	h.total--
	hc := h.households[r.id.HouseholdID]
	delete(hc.pending, r)
	if hc.members[r.id.MemberID]--; hc.members[r.id.MemberID] == 0 {
		delete(hc.members, r.id.MemberID)
	}
	if len(hc.members) == 0 {
		delete(h.households, r.id.HouseholdID)
	}
}

// revoke ends a pending reservation under the hub lock.
func (r *Reservation) revoke(reason closeReason) {
	r.revoked = reason
	if r.cancel != nil {
		r.cancel()
	}
	r.release()
}

// begin registers the upgrade with the shutdown drain before net/http can
// hand over the socket. The returned context keeps request values only.
func (r *Reservation) begin(ctx context.Context) (context.Context, error) {
	h := r.hub
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.stopped {
		return nil, ErrStopped
	}
	if r.released {
		if r.revoked == reasonRemovalUnconfirmed {
			return nil, ErrRecheck
		}
		return nil, auth.ErrNotSignedIn
	}
	ctx, r.cancel = context.WithCancel(context.WithoutCancel(ctx))
	h.wg.Add(1)
	return ctx, nil
}

// Serve upgrades a request that has passed the pipeline. Once upgraded,
// the socket and its session check belong to the hub. A refusal before
// upgrade goes back to the handler; Accept writes its own failure response.
func (r *Reservation) Serve(w http.ResponseWriter, req *http.Request) error {
	ctx, err := r.begin(req.Context())
	if err != nil {
		return err
	}
	hj := &hijackRecorder{ResponseWriter: w}
	ws, err := websocket.Accept(hj, req, &websocket.AcceptOptions{
		InsecureSkipVerify: true, // the pipeline applied the Origin rule (api.UpgradeGuard)
		CompressionMode:    websocket.CompressionDisabled,
	})
	if err != nil {
		defer r.hub.wg.Done()
		defer r.cancel()
		r.Release()
		if hj.raw != nil {
			_ = hj.raw.Close()
		}
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "live connection could not be opened", observability.Err(err))
		return nil
	}
	go r.hub.serve(ctx, r, librarySocket{Conn: ws, raw: hj.raw})
	return nil
}

// hijackRecorder keeps the TCP connection the WebSocket library hijacks, so
// that the connection can be cut whatever the library is waiting for.
type hijackRecorder struct {
	http.ResponseWriter
	raw net.Conn
}

func (h *hijackRecorder) Hijack() (net.Conn, *bufio.ReadWriter, error) {
	raw, rw, err := http.NewResponseController(h.ResponseWriter).Hijack()
	h.raw = raw
	return raw, rw, err
}

// Unwrap lets http.NewResponseController reach the writer underneath.
func (h *hijackRecorder) Unwrap() http.ResponseWriter { return h.ResponseWriter }

// socket is what a connection needs from the WebSocket: *websocket.Conn,
// and Cut.
type socket interface {
	Reader(ctx context.Context) (websocket.MessageType, io.Reader, error)
	Write(ctx context.Context, typ websocket.MessageType, p []byte) error
	Ping(ctx context.Context) error
	// Close sends the close frame and waits for the browser's, which the
	// library bounds poorly: after a data frame's header it reads the whole
	// announced payload first, with no deadline. Only closeWithin calls it.
	Close(code websocket.StatusCode, reason string) error
	// CloseNow closes without a close handshake: it waits for nothing from
	// the browser.
	CloseNow() error
	// Cut closes the TCP connection at once, ending whatever the library is
	// waiting for, a Close in progress included (a CloseNow then is a no-op
	// in the library).
	Cut() error
	SetReadLimit(n int64)
}

// librarySocket is the library's WebSocket with the TCP connection under
// it.
type librarySocket struct {
	*websocket.Conn
	raw net.Conn
}

func (s librarySocket) Cut() error { return s.raw.Close() }

// closeWithin closes ws with a close handshake, and cuts it if the browser
// has not answered within d.
func closeWithin(ctx context.Context, ws socket, d time.Duration, code websocket.StatusCode, reason string) {
	t := time.AfterFunc(d, func() { observability.Guard(ctx, func() { _ = ws.Cut() }) })
	defer t.Stop()
	_ = ws.Close(code, reason)
}

// serve owns a tracked upgrade through activation or bounded closure. A
// panic on the way ends this connection alone.
func (h *Hub) serve(ctx context.Context, res *Reservation, ws socket) {
	defer h.wg.Done()
	defer res.cancel()
	if observability.Guard(ctx, func() { h.upgrade(ctx, res, ws) }) {
		observability.Guard(ctx, func() {
			res.Release()
			_ = ws.Cut()
		})
	}
}

// upgrade opens the connection of a tracked upgrade, or closes it.
func (h *Hub) upgrade(ctx context.Context, res *Reservation, ws socket) {
	ws.SetReadLimit(readLimit)
	hello, err := h.encode(Message{Type: TypeHello, Payload: Hello{Version: h.cfg.Version}})
	if err != nil {
		res.Release()
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "live event could not be delivered",
			slog.String(keyMessageType, string(TypeHello)), observability.Err(err))
		closeWithin(ctx, ws, h.grace, websocket.StatusInternalError, "")
		return
	}

	checkErr := h.checkUpgrade(ctx)
	activeCtx, cancel := context.WithCancel(context.WithoutCancel(ctx))
	c := &conn{
		hub: h, ws: ws, id: res.id, res: res, abort: cancel,
		send: make(chan outgoing, h.cfg.SendQueue), terminal: make(chan outgoing, 1),
		revoking: make(chan struct{}), quit: make(chan struct{}), opened: h.now(),
	}
	c.send <- outgoing{typ: TypeHello, data: hello}
	reason := h.activate(ctx, c, checkErr)
	if reason == "" {
		go c.run(activeCtx)
		return
	}
	cancel()
	res.Release()
	if reason == reasonSessionCheckFailed {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "live session check failed", observability.Err(checkErr))
	}
	if code, handshake := closeCode(reason); handshake {
		closeWithin(ctx, ws, h.grace, code, closeText(reason))
	} else {
		_ = ws.Cut()
	}
}

// errCheckPanicked is what a session check that panicked answers.
var errCheckPanicked = errors.New("the session check panicked")

// checkUpgrade gives the checker a deadline and lets cancellation close the
// pending socket even if the checker is slow to return. The worker holds no
// socket or reservation and its result can never activate a closed upgrade.
func (h *Hub) checkUpgrade(ctx context.Context) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, checkTimeout(h.cfg.SessionCheckInterval))
	defer cancel()
	result := make(chan error, 1)
	go func(check SessionChecker) {
		err := errCheckPanicked
		observability.Guard(ctx, func() { err = check(ctx) })
		result <- err
	}(h.sessions)
	select {
	case <-ctx.Done():
		return ctx.Err()
	case err := <-result:
		if ctx.Err() != nil {
			return ctx.Err()
		}
		return err
	}
}

// activate moves a pending upgrade to the broadcast registry under the
// same lock that revokes it. A removal in progress gets to settle first.
func (h *Hub) activate(ctx context.Context, c *conn, checkErr error) closeReason {
	// Decided before the lock is taken: an error's own Is method is not run
	// under it.
	signedOut := errors.Is(checkErr, auth.ErrNotSignedIn)
	for {
		reason, pause := h.tryActivate(c, checkErr != nil, signedOut)
		if pause == nil {
			return reason
		}
		select {
		case <-pause.resumed:
		case <-ctx.Done():
		}
	}
}

// tryActivate is one try of activate. A pause means: wait for it and try
// again. The lock is given back by defer, so that a panic never leaves the
// hub locked.
func (h *Hub) tryActivate(c *conn, checkFailed, signedOut bool) (closeReason, *deliveryPause) {
	res := c.res
	h.mu.Lock()
	defer h.mu.Unlock()
	switch {
	case res.revoked != "":
		return res.revoked, nil
	case h.stopped || res.released:
		return reasonShutdown, nil
	case signedOut:
		return reasonSessionEnded, nil
	case checkFailed:
		return reasonSessionCheckFailed, nil
	}
	if pause := h.pauses[ToMember(c.id.HouseholdID, c.id.MemberID)]; pause != nil {
		return "", pause
	}
	hc := h.households[c.id.HouseholdID]
	delete(hc.pending, res)
	hc.conns[c] = struct{}{}
	h.metrics.connections.Inc()
	h.wg.Add(1)
	return "", nil
}

// remove takes a connection out of the registry and gives its place back.
func (h *Hub) remove(c *conn) {
	h.mu.Lock()
	defer h.mu.Unlock()
	hc := h.households[c.id.HouseholdID]
	delete(hc.conns, c)
	c.res.release()
	h.metrics.connections.Dec()
}

// Publish delivers msg to every connection of the audience: the household's
// connections that match, and no other household's.
func (h *Hub) Publish(ctx context.Context, to Audience, msg Message) {
	log := observability.FromContext(ctx)
	final := msg.Type == TypeSessionEnded
	targets := h.matching(to, final)
	data, err := h.encode(msg)
	if err != nil {
		if final {
			for _, c := range targets {
				c.stop(reasonSessionEnded)
			}
		}
		log.LogAttrs(ctx, slog.LevelError, "live event could not be delivered",
			slog.String(keyMessageType, string(msg.Type)), observability.Err(err))
		return
	}
	out := outgoing{typ: msg.Type, data: data, final: final}
	for _, c := range targets {
		if final {
			c.enqueueTerminal(ctx, out)
		} else {
			c.enqueue(out)
		}
	}
	log.LogAttrs(ctx, slog.LevelDebug, "live event published",
		slog.String(keyMessageType, string(msg.Type)), slog.String(keyAudience, to.kind.String()), slog.Int(keyAudienceSize, len(targets)))
}

// matching returns the open connections of the audience. A terminal
// event also revokes matching reservations, including pending handshakes,
// before another publish or an activation can select them.
func (h *Hub) matching(to Audience, final bool) []*conn {
	if to.kind == audienceNone {
		return nil
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	hc := h.households[to.household]
	if hc == nil {
		return nil
	}
	if final {
		for res := range hc.pending {
			if to.matches(res.id) {
				res.revoke(reasonSessionEnded)
			}
		}
	}
	var out []*conn
	for c := range hc.conns {
		if c.res.revoked == "" && to.matches(c.id) {
			if final {
				c.markRevoked()
			}
			out = append(out, c)
		}
	}
	return out
}

func (to Audience) matches(id auth.Identity) bool {
	return id.HouseholdID == to.household && (to.kind == audienceHousehold ||
		to.kind == audienceMember && id.MemberID == to.member ||
		to.kind == audienceSession && id.MemberID == to.member && string(id.SessionKey) == to.session)
}
