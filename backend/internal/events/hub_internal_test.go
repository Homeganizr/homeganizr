package events

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"sync"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/testutil"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// fakeSocket stands for a browser's WebSocket. Writes are recorded (or
// block, for a client that does not drain), reads wait for the test.
type fakeSocket struct {
	written chan []byte
	// block makes every write wait until its context ends: a client that
	// reads nothing.
	block bool
	// frames: nil is a data frame from the browser, an error is the browser
	// going away.
	frames  chan error
	pingErr error

	mu        sync.Mutex
	closeCode websocket.StatusCode
	cutOff    bool
	readLimit int64
	closed    chan struct{}
	once      sync.Once
}

func newFakeSocket() *fakeSocket {
	return &fakeSocket{written: make(chan []byte, 64), frames: make(chan error, 1), closed: make(chan struct{})}
}

func (f *fakeSocket) Reader(ctx context.Context) (websocket.MessageType, io.Reader, error) {
	select {
	case err := <-f.frames:
		return websocket.MessageText, nil, err
	case <-ctx.Done():
		return 0, nil, ctx.Err()
	case <-f.closed:
		return 0, nil, net.ErrClosed
	}
}

func (f *fakeSocket) Write(ctx context.Context, _ websocket.MessageType, p []byte) error {
	if f.block {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-f.closed:
			return net.ErrClosed
		}
	}
	select {
	case <-f.closed:
		return net.ErrClosed
	default:
	}
	f.written <- p
	return nil
}

func (f *fakeSocket) Ping(context.Context) error { return f.pingErr }

func (f *fakeSocket) Close(code websocket.StatusCode, _ string) error {
	f.mu.Lock()
	f.closeCode = code
	f.mu.Unlock()
	f.once.Do(func() { close(f.closed) })
	return nil
}

func (f *fakeSocket) CloseNow() error {
	f.mu.Lock()
	f.cutOff = true
	f.mu.Unlock()
	f.once.Do(func() { close(f.closed) })
	return nil
}

func (f *fakeSocket) SetReadLimit(n int64) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.readLimit = n
}

// waitClosed waits for the socket to be closed, and returns the close code
// sent (zero when it was cut off without one).
func (f *fakeSocket) waitClosed(t *testing.T) (websocket.StatusCode, bool) {
	t.Helper()
	select {
	case <-f.closed:
	case <-time.After(5 * time.Second):
		t.Fatal("the connection was not closed")
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.closeCode, f.cutOff
}

// next returns the next message written, decoded.
func (f *fakeSocket) next(t *testing.T) testMessage {
	t.Helper()
	select {
	case p := <-f.written:
		var m testMessage
		require.NoError(t, json.Unmarshal(p, &m))
		return m
	case <-time.After(5 * time.Second):
		t.Fatal("no message written")
		return testMessage{}
	}
}

// nothingMore checks that nothing else was written.
func (f *fakeSocket) nothingMore(t *testing.T) {
	t.Helper()
	select {
	case p := <-f.written:
		t.Fatalf("unexpected message: %s", p)
	case <-time.After(30 * time.Millisecond):
	}
}

// isClosed reports whether the socket was closed.
func (f *fakeSocket) isClosed() bool {
	select {
	case <-f.closed:
		return true
	default:
		return false
	}
}

// testMessage is what testEncode writes.
type testMessage struct {
	Type    MessageType     `json:"type"`
	Payload json.RawMessage `json:"payload"`
}

func testEncode(m Message) ([]byte, error) {
	if m.Payload == errPayload {
		return nil, errors.New("cannot encode this")
	}
	return json.Marshal(map[string]any{"type": m.Type, "payload": m.Payload})
}

// errPayload is a payload testEncode refuses.
var errPayload = struct{ bad bool }{true}

// testHub is a running hub with recorded logs and metrics.
type testHub struct {
	*Hub
	ctx  context.Context //nolint:containedctx // a test fixture: the connections' context
	logs *logtest.Recorder
	reg  *prometheus.Registry
	stop func()
}

func newTestHub(t *testing.T, cfg Config, sessions SessionChecker) testHub {
	t.Helper()
	if cfg.MaxConnectionsPerMember == 0 {
		cfg.MaxConnectionsPerMember = 10
	}
	if cfg.PingInterval == 0 {
		cfg.PingInterval = time.Hour
	}
	if cfg.SessionCheckInterval == 0 {
		cfg.SessionCheckInterval = time.Hour
	}
	if sessions == nil {
		sessions = func(context.Context) error { return nil }
	}
	cfg.Version = "1.2.3"
	reg := prometheus.NewRegistry()
	h, err := NewHub(cfg, testEncode, sessions, reg)
	require.NoError(t, err)
	ctx, logs := logtest.Context(t, t.Context())
	runCtx, cancel := context.WithCancel(ctx)
	done := make(chan struct{})
	go func() {
		defer close(done)
		h.Run(runCtx)
	}()
	stop := func() {
		cancel()
		<-done
	}
	t.Cleanup(stop)
	return testHub{Hub: h, ctx: ctx, logs: logs, reg: reg, stop: stop}
}

// open opens a connection for id and returns its socket, after its hello.
func (h testHub) open(t *testing.T, id auth.Identity) *fakeSocket {
	t.Helper()
	f := newFakeSocket()
	h.openSocket(t, id, f)
	assert.Equal(t, TypeHello, f.next(t).Type)
	return f
}

func (h testHub) openSocket(t *testing.T, id auth.Identity, f *fakeSocket) {
	t.Helper()
	res, err := h.Reserve(id)
	require.NoError(t, err)
	h.serve(auth.With(h.ctx, id), res, f)
}

func identity(household, member uuid.UUID, session string) auth.Identity {
	return auth.Identity{HouseholdID: household, MemberID: member, SessionKey: []byte(session)}
}

// Messages reach their audience in their own household, and nothing reaches
// another household: not even a connection there that has the same member
// id and session key.
func TestDeliveryNeverCrossesHouseholds(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	h1, h2 := uuid.New(), uuid.New()
	m1, m2 := uuid.New(), uuid.New()
	a := h.open(t, identity(h1, m1, "session-a"))
	b := h.open(t, identity(h1, m1, "session-b"))
	c := h.open(t, identity(h1, m2, "session-c"))
	// The same member and session as a, in another household.
	other := h.open(t, identity(h2, m1, "session-a"))

	h.Publish(h.ctx, ToHousehold(h1), Message{Type: TypeMeUpdated, Payload: "household"})
	h.Publish(h.ctx, ToMember(h1, m1), Message{Type: TypeMeUpdated, Payload: "member"})
	h.Publish(h.ctx, ToSession(h1, m1, []byte("session-a")), Message{Type: TypeMeUpdated, Payload: "session"})

	for _, want := range []string{`"household"`, `"member"`, `"session"`} {
		assert.JSONEq(t, want, string(a.next(t).Payload))
	}
	for _, want := range []string{`"household"`, `"member"`} {
		assert.JSONEq(t, want, string(b.next(t).Payload))
	}
	assert.JSONEq(t, `"household"`, string(c.next(t).Payload))
	for _, f := range []*fakeSocket{a, b, c, other} {
		f.nothingMore(t)
	}

	// The other household's own messages stay there.
	h.Publish(h.ctx, ToHousehold(h2), Message{Type: TypeMeUpdated, Payload: "h2"})
	assert.JSONEq(t, `"h2"`, string(other.next(t).Payload))
	for _, f := range []*fakeSocket{a, b, c} {
		f.nothingMore(t)
	}

	sizes := map[string]float64{}
	for _, l := range h.logs.Find("live event published") {
		assert.Equal(t, "DEBUG", l.Level)
		sizes[l.Str(keyAudience)] += l.Attrs[keyAudienceSize].(float64)
	}
	assert.Equal(t, map[string]float64{"household": 3 + 1, "member": 2, "session": 1}, sizes)
}

// An audience that names no household, member or session reaches nobody.
func TestAnIncompleteAudienceReachesNobody(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	f := h.open(t, identity(uuid.New(), uuid.New(), "s"))
	for _, to := range []Audience{{}, ToHousehold(uuid.Nil), ToMember(uuid.New(), uuid.Nil), ToSession(uuid.New(), uuid.New(), nil)} {
		h.Publish(h.ctx, to, Message{Type: TypeMeUpdated, Payload: "x"})
	}
	f.nothingMore(t)
}

// hello is the first message, with the server's version.
func TestHelloComesFirstWithTheVersion(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	f := newFakeSocket()
	h.openSocket(t, identity(uuid.New(), uuid.New(), "s"), f)
	m := f.next(t)
	assert.Equal(t, TypeHello, m.Type)
	assert.JSONEq(t, `{"Version":"1.2.3"}`, string(m.Payload))
	f.mu.Lock()
	assert.Equal(t, int64(readLimit), f.readLimit, "frames from the browser are limited")
	f.mu.Unlock()
}

// session.ended reaches that session's connections alone, which close with
// a normal closure once it is written.
func TestSessionEndedClosesOnlyThatSession(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	hh, m := uuid.New(), uuid.New()
	ended := h.open(t, identity(hh, m, "ended"))
	alsoEnded := h.open(t, identity(hh, m, "ended"))
	kept := h.open(t, identity(hh, m, "kept"))

	h.Publish(h.ctx, ToSession(hh, m, []byte("ended")), Message{Type: TypeSessionEnded})
	for _, f := range []*fakeSocket{ended, alsoEnded} {
		assert.Equal(t, TypeSessionEnded, f.next(t).Type)
		code, cut := f.waitClosed(t)
		assert.Equal(t, websocket.StatusNormalClosure, code)
		assert.False(t, cut)
	}
	kept.nothingMore(t)
	assert.False(t, kept.isClosed())

	require.Eventually(t, func() bool { return len(h.logs.Find("live connection closed")) == 2 }, 5*time.Second, 5*time.Millisecond)
	for _, l := range h.logs.Find("live connection closed") {
		assert.Equal(t, "INFO", l.Level)
		assert.Equal(t, "session_ended", l.Str(keyCloseReason))
		assert.Equal(t, m.String(), l.Str(observability.KeyMemberID))
		assert.Contains(t, l.Attrs, observability.KeyDurationMS)
	}
}

// A client that does not drain its queue is dropped with a Warn; the
// member's other connection keeps receiving.
func TestASlowClientIsDropped(t *testing.T) {
	h := newTestHub(t, Config{SendQueue: 2}, nil)
	hh, m := uuid.New(), uuid.New()
	slow := newFakeSocket()
	slow.block = true
	h.openSocket(t, identity(hh, m, "slow"), slow)
	fast := h.open(t, identity(hh, m, "fast"))

	// The writer is stuck on hello; the queue holds two; the third drops it.
	for i := range 3 {
		h.Publish(h.ctx, ToMember(hh, m), Message{Type: TypeMeUpdated, Payload: i})
	}
	_, cut := slow.waitClosed(t)
	assert.True(t, cut, "cut off without a close handshake")
	for i := range 3 {
		assert.Equal(t, TypeMeUpdated, fast.next(t).Type, "message %d", i)
	}
	assert.False(t, fast.isClosed())

	require.Eventually(t, func() bool { return len(h.logs.Find("live connection closed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	warn := h.logs.One("live client too slow: dropped")
	assert.Equal(t, "WARN", warn.Level)
	assert.Equal(t, m.String(), warn.Str(observability.KeyMemberID))
	assert.Equal(t, "slow_client", h.logs.One("live connection closed").Str(keyCloseReason))
	assert.InDelta(t, 1, testutil.ToFloat64(h.metrics.connections), 0, "the dropped one is no longer counted")
}

// Any data frame from the browser closes the connection: it sends nothing.
func TestADataFrameFromTheBrowserClosesTheConnection(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	f := h.open(t, identity(uuid.New(), uuid.New(), "s"))
	f.frames <- nil
	code, _ := f.waitClosed(t)
	assert.Equal(t, websocket.StatusPolicyViolation, code)
	require.Eventually(t, func() bool { return len(h.logs.Find("live connection closed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	assert.Equal(t, "client_message", h.logs.One("live connection closed").Str(keyCloseReason))
}

// A browser that goes away is logged as such.
func TestABrowserThatGoesAwayIsForgotten(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	f := h.open(t, identity(uuid.New(), uuid.New(), "s"))
	f.frames <- websocket.CloseError{Code: websocket.StatusGoingAway}
	f.waitClosed(t)
	require.Eventually(t, func() bool { return len(h.logs.Find("live connection closed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	assert.Equal(t, "client_closed", h.logs.One("live connection closed").Str(keyCloseReason))
	assert.InDelta(t, 0, testutil.ToFloat64(h.metrics.connections), 0)
}

// A connection that does not answer a ping is cut off.
func TestAConnectionThatMissesAPingIsCutOff(t *testing.T) {
	h := newTestHub(t, Config{PingInterval: 5 * time.Millisecond}, nil)
	f := newFakeSocket()
	f.pingErr = errors.New("no pong")
	h.openSocket(t, identity(uuid.New(), uuid.New(), "s"), f)
	_, cut := f.waitClosed(t)
	assert.True(t, cut)
	require.Eventually(t, func() bool { return len(h.logs.Find("live connection closed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	assert.Equal(t, "ping_timeout", h.logs.One("live connection closed").Str(keyCloseReason))
}

// The session is checked on a timer, with the connection's identity: a
// session that is gone ends the connection with session.ended; a check
// that fails is logged and the connection stays.
func TestTheSessionIsCheckedOnATimer(t *testing.T) {
	var (
		mu     sync.Mutex
		answer error
		seen   []auth.Identity
	)
	check := func(ctx context.Context) error {
		id, _ := auth.From(ctx)
		mu.Lock()
		defer mu.Unlock()
		seen = append(seen, id)
		return answer
	}
	h := newTestHub(t, Config{SessionCheckInterval: 5 * time.Millisecond}, check)
	id := identity(uuid.New(), uuid.New(), "s")
	f := h.open(t, id)

	require.Eventually(t, func() bool { mu.Lock(); defer mu.Unlock(); return len(seen) >= 2 }, 5*time.Second, time.Millisecond)
	mu.Lock()
	assert.Equal(t, id, seen[0], "checked as the connection's member and session")
	answer = errors.New("database down")
	mu.Unlock()
	require.Eventually(t, func() bool { return len(h.logs.Find("live session check failed")) > 0 }, 5*time.Second, time.Millisecond)
	assert.Equal(t, "ERROR", h.logs.Find("live session check failed")[0].Level)
	assert.False(t, f.isClosed(), "a failed check keeps the connection")

	mu.Lock()
	answer = auth.ErrNotSignedIn
	mu.Unlock()
	assert.Equal(t, TypeSessionEnded, f.next(t).Type)
	code, _ := f.waitClosed(t)
	assert.Equal(t, websocket.StatusNormalClosure, code)
}

// A member holds at most the configured number of connections; a place is
// given back when its connection closes, or when it is released unused.
func TestTheConnectionLimitPerMember(t *testing.T) {
	h := newTestHub(t, Config{MaxConnectionsPerMember: 2}, nil)
	hh, m := uuid.New(), uuid.New()
	first := h.open(t, identity(hh, m, "s"))
	unused, err := h.Reserve(identity(hh, m, "s"))
	require.NoError(t, err)
	_, err = h.Reserve(identity(hh, m, "s"))
	require.ErrorIs(t, err, ErrTooManyConnections)

	// Another member of the household, or of another household, is not
	// held back.
	_, err = h.Reserve(identity(hh, uuid.New(), "x"))
	require.NoError(t, err)
	_, err = h.Reserve(identity(uuid.New(), m, "x"))
	require.NoError(t, err)

	unused.Release()
	unused.Release()
	second, err := h.Reserve(identity(hh, m, "s"))
	require.NoError(t, err)
	_, err = h.Reserve(identity(hh, m, "s"))
	require.ErrorIs(t, err, ErrTooManyConnections)

	first.frames <- errors.New("gone")
	first.waitClosed(t)
	require.Eventually(t, func() bool {
		r, err := h.Reserve(identity(hh, m, "s"))
		if err == nil {
			r.Release()
		}
		return err == nil
	}, 5*time.Second, time.Millisecond, "the closed connection's place is free")
	second.Release()
}

// On shutdown every connection is closed with "going away", and no other
// opens.
func TestShutdownClosesEveryConnection(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	a := h.open(t, identity(uuid.New(), uuid.New(), "a"))
	b := h.open(t, identity(uuid.New(), uuid.New(), "b"))
	pending, err := h.Reserve(identity(uuid.New(), uuid.New(), "c"))
	require.NoError(t, err)

	h.stop()
	for _, f := range []*fakeSocket{a, b} {
		code, _ := f.waitClosed(t)
		assert.Equal(t, websocket.StatusGoingAway, code)
	}
	// A handshake that was under way when the hub stopped is closed at once.
	late := newFakeSocket()
	h.serve(h.ctx, pending, late)
	code, _ := late.waitClosed(t)
	assert.Equal(t, websocket.StatusGoingAway, code)
	_, err = h.Reserve(identity(uuid.New(), uuid.New(), "d"))
	require.ErrorIs(t, err, ErrStopped)

	assert.InDelta(t, 2, h.logs.One("live connections closed").Attrs[keyConnections], 0)
	for _, l := range h.logs.Find("live connection closed") {
		assert.Equal(t, "shutdown", l.Str(keyCloseReason))
	}
	assert.InDelta(t, 0, testutil.ToFloat64(h.metrics.connections), 0)
}

// The metrics count open connections and delivered messages by type, never
// by household.
func TestTheMetrics(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	hh, m := uuid.New(), uuid.New()
	a := h.open(t, identity(hh, m, "a"))
	b := h.open(t, identity(hh, m, "b"))
	assert.InDelta(t, 2, testutil.ToFloat64(h.metrics.connections), 0)
	h.Publish(h.ctx, ToMember(hh, m), Message{Type: TypeMeUpdated, Payload: 1})
	a.next(t)
	b.next(t)
	require.Eventually(t, func() bool {
		return testutil.ToFloat64(h.metrics.delivered.WithLabelValues(string(TypeMeUpdated))) == 2
	}, 5*time.Second, time.Millisecond)
	assert.InDelta(t, 2, testutil.ToFloat64(h.metrics.delivered.WithLabelValues(string(TypeHello))), 0)
	assert.InDelta(t, 0, testutil.ToFloat64(h.metrics.delivered.WithLabelValues(string(TypeSessionEnded))), 0)

	families, err := h.reg.Gather()
	require.NoError(t, err)
	for _, f := range families {
		for _, metric := range f.GetMetric() {
			for _, l := range metric.GetLabel() {
				assert.Equal(t, "type", l.GetName(), "%s is labelled by message type only", f.GetName())
			}
		}
	}
}

// A message that cannot be encoded is an Error, and reaches nobody.
func TestAMessageThatCannotBeEncodedIsAnError(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	hh := uuid.New()
	f := h.open(t, identity(hh, uuid.New(), "s"))
	h.Publish(h.ctx, ToHousehold(hh), Message{Type: TypeMeUpdated, Payload: errPayload})
	f.nothingMore(t)
	line := h.logs.One("live event could not be delivered")
	assert.Equal(t, "ERROR", line.Level)
	assert.Equal(t, string(TypeMeUpdated), line.Str(keyMessageType))
}

// Opening and closing are logged at Info, with ids only.
func TestOpeningAndClosingAreLogged(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	hh, m := uuid.New(), uuid.New()
	ctx := observability.WithHouseholdID(h.ctx, hh.String())
	f := newFakeSocket()
	res, err := h.Reserve(identity(hh, m, "secret-session-key"))
	require.NoError(t, err)
	h.serve(auth.With(ctx, identity(hh, m, "secret-session-key")), res, f)
	f.next(t)
	f.frames <- errors.New("gone")
	f.waitClosed(t)
	require.Eventually(t, func() bool { return len(h.logs.Find("live connection closed")) == 1 }, 5*time.Second, time.Millisecond)

	opened := h.logs.One("live connection opened")
	assert.Equal(t, "INFO", opened.Level)
	assert.Equal(t, m.String(), opened.Str(observability.KeyMemberID))
	assert.Equal(t, hh.String(), opened.Str(observability.KeyHouseholdID))
	closed := h.logs.One("live connection closed")
	assert.Equal(t, hh.String(), closed.Str(observability.KeyHouseholdID))
	assert.NotContains(t, h.logs.Text(), "secret-session-key")
}
