package events

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/testutil"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events/eventstest"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// fakeSocket stands for a browser's WebSocket. Writes are recorded (or
// block, for a client that does not drain), reads wait for the test.
type fakeSocket struct {
	written chan []byte
	// block makes every write wait until its context ends: a client that
	// reads nothing. Each write first says so on writing.
	block bool
	// frames: nil is a data frame from the browser, an error is the browser
	// going away.
	frames  chan error
	pingErr error
	pings   atomic.Int32
	// hold, when set, makes every write wait until it is closed (or the
	// write's context ends); each write first says so on writing.
	hold    chan struct{}
	writing chan struct{}
	// hangClose makes the close handshake wait for the peer, which never
	// answers: it ends only when the TCP connection is cut (Cut), as when
	// the library reads an announced payload inside Close. No context of
	// the connection's ends it.
	hangClose bool

	mu        sync.Mutex
	writeErr  error
	closeCode websocket.StatusCode
	cutOff    bool
	readLimit int64
	closed    chan struct{}
	once      sync.Once
	// panicIn names the method that panics once: "read", "write", "ping",
	// "cut" or "limit" (SetReadLimit).
	panicIn string
	// severed is closed by Cut.
	severed   chan struct{}
	severOnce sync.Once
}

func newFakeSocket() *fakeSocket {
	return &fakeSocket{
		written: make(chan []byte, 64), frames: make(chan error, 1), closed: make(chan struct{}),
		writing: make(chan struct{}, 64), severed: make(chan struct{}),
	}
}

// drop closes the connection without a handshake, as the library does when
// the context of a read or a write in progress ends. Like the library, it
// does nothing to a connection already closed: a context that ends after a
// clean close handshake (the connection's abort, once it has closed) is not
// a cut.
func (f *fakeSocket) drop() {
	f.once.Do(func() {
		f.mu.Lock()
		f.cutOff = true
		f.mu.Unlock()
		close(f.closed)
	})
}

// maybePanic panics in the method named by panicIn, the first time it is
// called.
func (f *fakeSocket) maybePanic(method string) {
	f.mu.Lock()
	due := f.panicIn == method
	if due {
		f.panicIn = ""
	}
	f.mu.Unlock()
	if due {
		panic(panicMarker)
	}
}

func (f *fakeSocket) Reader(ctx context.Context) (websocket.MessageType, io.Reader, error) {
	f.maybePanic("read")
	select {
	case err := <-f.frames:
		return websocket.MessageText, nil, err
	case <-ctx.Done():
		f.drop()
		return 0, nil, ctx.Err()
	case <-f.closed:
		return 0, nil, net.ErrClosed
	}
}

func (f *fakeSocket) Write(ctx context.Context, _ websocket.MessageType, p []byte) error {
	f.maybePanic("write")
	if f.block {
		f.writing <- struct{}{}
		select {
		case <-ctx.Done():
			f.drop()
			return ctx.Err()
		case <-f.closed:
			return net.ErrClosed
		}
	}
	if f.hold != nil {
		f.writing <- struct{}{}
		select {
		case <-f.hold:
		case <-ctx.Done():
			f.drop()
			return ctx.Err()
		}
	}
	f.mu.Lock()
	err := f.writeErr
	f.mu.Unlock()
	if err != nil {
		return err
	}
	select {
	case <-f.closed:
		return net.ErrClosed
	default:
	}
	f.written <- p
	return nil
}

func (f *fakeSocket) Ping(context.Context) error {
	f.pings.Add(1)
	f.maybePanic("ping")
	return f.pingErr
}

func (f *fakeSocket) Close(code websocket.StatusCode, _ string) error {
	f.mu.Lock()
	f.closeCode = code
	f.mu.Unlock()
	if f.hangClose {
		select {
		case <-f.severed:
		case <-time.After(10 * time.Second):
		}
		f.drop()
		return net.ErrClosed
	}
	f.once.Do(func() { close(f.closed) })
	return nil
}

func (f *fakeSocket) CloseNow() error {
	f.drop()
	return nil
}

func (f *fakeSocket) Cut() error {
	f.severOnce.Do(func() { close(f.severed) })
	f.drop()
	f.maybePanic("cut")
	return nil
}

// wasSevered reports whether Cut was called.
func (f *fakeSocket) wasSevered() bool {
	select {
	case <-f.severed:
		return true
	default:
		return false
	}
}

func (f *fakeSocket) SetReadLimit(n int64) {
	f.maybePanic("limit")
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
	if cfg.MaxConnections == 0 {
		cfg.MaxConnections = 1000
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
	res, err := h.Reserve(h.ctx, id)
	require.NoError(t, err)
	ctx, err := res.begin(auth.With(h.ctx, id))
	require.NoError(t, err)
	h.serve(ctx, res, f)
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

// The fake socket, like the library, does not count as a cut what happens
// after a clean close: the connection cancels its context once the close
// handshake is done, and its reader may see that before it sees the close.
func TestTheFakeSocketKeepsACleanCloseClean(t *testing.T) {
	f := newFakeSocket()
	require.NoError(t, f.Close(websocket.StatusNormalClosure, ""))
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	f.drop() // the reader saw its context end first
	_, _, _ = f.Reader(ctx)
	require.NoError(t, f.CloseNow())
	code, cut := f.waitClosed(t)
	assert.Equal(t, websocket.StatusNormalClosure, code)
	assert.False(t, cut)
}

func TestTerminalEventRevokesPendingHandshake(t *testing.T) {
	for _, audience := range []string{"member", "session"} {
		t.Run(audience, func(t *testing.T) {
			hh, member := uuid.New(), uuid.New()
			revoked := identity(hh, member, "revoked")
			checking := make(chan context.Context, 1)
			release := make(chan struct{})
			defer close(release)
			h := newTestHub(t, Config{MaxConnectionsPerMember: 1, MaxConnections: 2}, func(ctx context.Context) error {
				id, _ := auth.From(ctx)
				if string(id.SessionKey) == string(revoked.SessionKey) {
					checking <- ctx
					<-release // Model a paused checker returning a stale success.
				}
				return nil
			})
			to := ToSession(hh, member, revoked.SessionKey)
			if audience == "member" {
				to = ToMember(hh, member)
			}
			stays := h.open(t, identity(hh, uuid.New(), "survivor"))
			f := newFakeSocket()
			pending := startPending(t, h, revoked, f)
			checkCtx := <-checking

			h.Publish(h.ctx, ToHousehold(hh), Message{Type: TypePlacesChanged})
			assert.Equal(t, TypePlacesChanged, stays.next(t).Type)
			h.Publish(h.ctx, to, Message{Type: TypeSessionEnded})
			require.ErrorIs(t, checkCtx.Err(), context.Canceled)

			// The pending check is still paused. Both places are already free.
			replacement := h.open(t, identity(hh, member, "replacement"))
			code, _ := f.waitClosed(t)
			assert.Equal(t, websocket.StatusNormalClosure, code)
			<-pending
			require.Empty(t, f.written, "a revoked pending socket never writes even hello")
			assert.InDelta(t, 2, testutil.ToFloat64(h.metrics.connections), 0)
			h.Publish(h.ctx, ToHousehold(hh), Message{Type: TypeMembersChanged})
			assert.Equal(t, TypeMembersChanged, stays.next(t).Type)
			assert.Equal(t, TypeMembersChanged, replacement.next(t).Type)
		})
	}
}

func startPending(t *testing.T, h testHub, id auth.Identity, f *fakeSocket) <-chan struct{} {
	t.Helper()
	res, err := h.Reserve(h.ctx, id)
	require.NoError(t, err)
	ctx, err := res.begin(auth.With(h.ctx, id))
	require.NoError(t, err)
	done := make(chan struct{})
	go func() {
		defer close(done)
		h.serve(ctx, res, f)
	}()
	return done
}

func TestShutdownDrainsPendingHandshakeWithPausedChecker(t *testing.T) {
	checking := make(chan context.Context, 1)
	release := make(chan struct{})
	defer close(release)
	h := newTestHub(t, Config{}, func(ctx context.Context) error {
		checking <- ctx
		<-release
		return nil
	})
	h.grace = 30 * time.Millisecond
	f := newFakeSocket()
	f.hangClose = true
	pending := startPending(t, h, identity(uuid.New(), uuid.New(), "pending"), f)
	checkCtx := <-checking

	stopped := make(chan struct{})
	go func() {
		h.stop()
		close(stopped)
	}()
	select {
	case <-stopped:
	case <-time.After(time.Second):
		t.Fatal("shutdown waited for the paused checker")
	}
	require.ErrorIs(t, checkCtx.Err(), context.Canceled)
	select {
	case <-f.closed:
	default:
		t.Fatal("shutdown returned before the pending socket closed")
	}
	<-pending
	code, _ := f.waitClosed(t)
	assert.Equal(t, websocket.StatusGoingAway, code)
	assert.Empty(t, f.written)
	assert.Zero(t, h.total)
}

func TestMemberRemovalGatesSelectedQueuedAndNewConnections(t *testing.T) {
	for _, outcome := range []string{"commit", "rollback", "unconfirmed"} {
		t.Run(outcome, func(t *testing.T) {
			hh, member := uuid.New(), uuid.New()
			to := ToMember(hh, member)
			newCheck := make(chan context.Context, 1)
			h := newTestHub(t, Config{SendQueue: 2}, func(ctx context.Context) error {
				id, _ := auth.From(ctx)
				if string(id.SessionKey) == "new" {
					newCheck <- ctx
				}
				return nil
			})
			f := newFakeSocket()
			hold := make(chan struct{})
			f.hold = hold
			var releaseWrite sync.Once
			t.Cleanup(func() { releaseWrite.Do(func() { close(hold) }) })
			h.openSocket(t, identity(hh, member, "open"), f)
			select {
			case <-f.writing:
			case <-time.After(time.Second):
				t.Fatal("hello never started writing")
			}
			selected := h.matching(to, false)
			require.Len(t, selected, 1)
			h.Publish(h.ctx, to, Message{Type: TypePlacesChanged})
			survivor := h.open(t, identity(hh, uuid.New(), "other member"))

			type paused struct {
				resume func(bool)
				err    error
			}
			wait := make(chan paused, 1)
			go func() {
				resume, err := h.PauseMemberDelivery(h.ctx, hh, member)
				wait <- paused{resume, err}
			}()
			require.Eventually(t, func() bool {
				h.mu.Lock()
				defer h.mu.Unlock()
				return h.pauses[to] != nil
			}, time.Second, time.Millisecond)
			require.Empty(t, wait, "the transaction still needs the in-flight write to finish")
			releaseWrite.Do(func() { close(hold) })
			assert.Equal(t, TypeHello, f.next(t).Type)
			pause := <-wait
			finished := false
			defer func() {
				if !finished {
					pause.resume(false)
				}
			}()
			require.NoError(t, pause.err)

			newcomer := newFakeSocket()
			pending := startPending(t, h, identity(hh, member, "new"), newcomer)
			select {
			case checkCtx := <-newCheck:
				<-checkCtx.Done()
			case <-time.After(time.Second):
				t.Fatal("the new upgrade did not recheck its session")
			}
			h.Publish(h.ctx, ToHousehold(hh), Message{Type: TypeTasksChanged})
			assert.Equal(t, TypeTasksChanged, survivor.next(t).Type)
			require.Empty(t, f.written, "ordinary backlog waits while removal is unresolved")

			switch outcome {
			case "commit":
				// The commit is visible while publication is still pending.
				data, err := testEncode(Message{Type: TypeMembersChanged})
				require.NoError(t, err)
				for range cap(selected[0].send) + 2 {
					selected[0].enqueue(outgoing{typ: TypeMembersChanged, data: data})
				}
				h.Publish(h.ctx, to, Message{Type: TypeSessionEnded})
				assert.Equal(t, TypeSessionEnded, f.next(t).Type)
				code, _ := f.waitClosed(t)
				assert.Equal(t, websocket.StatusNormalClosure, code)
				<-pending
				assert.Empty(t, f.written)
				assert.Empty(t, newcomer.written, "a new upgrade closes before hello")
			case "unconfirmed":
				id := identity(hh, member, "reserved")
				res, err := h.Reserve(h.ctx, id)
				require.NoError(t, err)

				pause.resume(true)
				finished = true
				_, err = res.begin(h.ctx)
				require.ErrorIs(t, err, ErrRecheck)
				<-pending
				for _, closed := range []*fakeSocket{f, newcomer} {
					code, cut := closed.waitClosed(t)
					assert.Zero(t, code)
					assert.True(t, cut)
					assert.Empty(t, closed.written)
				}
				assert.Empty(t, selected[0].send)
				h.Publish(h.ctx, ToHousehold(hh), Message{Type: TypePlacesChanged})
				assert.Equal(t, TypePlacesChanged, survivor.next(t).Type)
				replacement := h.open(t, id)
				h.Publish(h.ctx, to, Message{Type: TypeTasksChanged})
				assert.Equal(t, TypeTasksChanged, replacement.next(t).Type)
			case "rollback":
				pause.resume(false)
				finished = true
				assert.Equal(t, TypePlacesChanged, f.next(t).Type)
				assert.Equal(t, TypeTasksChanged, f.next(t).Type)
				assert.Equal(t, TypeHello, newcomer.next(t).Type)
				<-pending
			}
		})
	}
}

func TestMemberPauseCutsAndDrainsOnlyStalledMemberWrites(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	hh, member := uuid.New(), uuid.New()
	id := identity(hh, member, "slow")
	slow, unrelated := newFakeSocket(), newFakeSocket()
	slow.block, unrelated.block = true, true
	h.openSocket(t, id, slow)
	h.openSocket(t, identity(hh, uuid.New(), "unrelated"), unrelated)
	for _, f := range []*fakeSocket{slow, unrelated} {
		select {
		case <-f.writing:
		case <-time.After(time.Second):
			t.Fatal("the socket did not start a write")
		}
	}
	fast := h.open(t, identity(hh, member, "fast"))
	ctx, cancel := context.WithTimeout(h.ctx, time.Second)
	defer cancel()
	finish, err := h.PauseMemberDelivery(ctx, hh, member)
	defer finish(false)
	require.NoError(t, err, "drains before the ordinary write timeout")
	assert.True(t, slow.wasSevered())
	assert.False(t, unrelated.wasSevered())
	assert.False(t, fast.isClosed())

	h.mu.Lock()
	defer h.mu.Unlock()
	require.Len(t, h.writes, 1)
	for c := range h.writes {
		assert.Same(t, unrelated, c.ws)
	}
}

func TestHandshakeFailsClosedOnSessionRecheck(t *testing.T) {
	for _, tc := range []struct {
		name string
		err  error
		code websocket.StatusCode
	}{
		{"revoked before reserve", auth.ErrNotSignedIn, websocket.StatusNormalClosure},
		{"check unavailable", errors.New("database down"), websocket.StatusInternalError},
	} {
		t.Run(tc.name, func(t *testing.T) {
			h := newTestHub(t, Config{MaxConnectionsPerMember: 1}, func(context.Context) error { return tc.err })
			id := identity(uuid.New(), uuid.New(), "session")
			h.Publish(h.ctx, ToMember(id.HouseholdID, id.MemberID), Message{Type: TypeSessionEnded})
			f := newFakeSocket()
			h.openSocket(t, id, f)
			code, _ := f.waitClosed(t)
			assert.Equal(t, tc.code, code)
			require.Empty(t, f.written)
			res, err := h.Reserve(h.ctx, id)
			require.NoError(t, err, "a failed handshake releases the slot")
			res.Release()
		})
	}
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
	// The fast one drains each before the next, so that its own queue of
	// two never fills, however slowly the test runs.
	for i := range 3 {
		h.Publish(h.ctx, ToMember(hh, m), Message{Type: TypeMeUpdated, Payload: i})
		assert.Equal(t, TypeMeUpdated, fast.next(t).Type, "message %d", i)
	}
	_, cut := slow.waitClosed(t)
	assert.True(t, cut, "cut off without a close handshake")
	assert.False(t, fast.isClosed())

	require.Eventually(t, func() bool { return len(h.logs.Find("live connection closed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	warn := h.logs.One("live client too slow: dropped")
	assert.Equal(t, "WARN", warn.Level)
	assert.Equal(t, m.String(), warn.Str(observability.KeyMemberID))
	assert.Equal(t, "slow_client", h.logs.One("live connection closed").Str(keyCloseReason))
	assert.InDelta(t, 1, testutil.ToFloat64(h.metrics.connections), 0, "the dropped one is no longer counted")
}

// Any data frame from the browser cuts the connection, without a close
// handshake: the browser sends nothing, and a close handshake would wait for
// the frame's payload, which may never come.
func TestADataFrameFromTheBrowserCutsTheConnection(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	f := newFakeSocket()
	f.hangClose = true
	h.openSocket(t, identity(uuid.New(), uuid.New(), "s"), f)
	f.next(t)
	f.frames <- nil
	code, cut := f.waitClosed(t)
	assert.True(t, cut)
	assert.Zero(t, code, "no close frame")
	require.Eventually(t, func() bool { return len(h.logs.Find("live connection closed")) == 1 }, 5*time.Second, 5*time.Millisecond)
	assert.Equal(t, "client_message", h.logs.One("live connection closed").Str(keyCloseReason))
}

// A connection gives its places back as soon as it is decided to end, not
// once the browser has answered the close, and a close the browser never
// answers is cut once the hub's grace is over.
func TestAClosingConnectionGivesItsPlaceBackAtOnce(t *testing.T) {
	h := newTestHub(t, Config{MaxConnectionsPerMember: 1, MaxConnections: 1}, nil)
	h.grace = time.Second
	hh, m := uuid.New(), uuid.New()
	f := newFakeSocket()
	f.hangClose = true
	h.openSocket(t, identity(hh, m, "s"), f)
	f.next(t)
	start := time.Now()
	h.Publish(h.ctx, ToSession(hh, m, []byte("s")), Message{Type: TypeSessionEnded})
	require.Eventually(t, func() bool {
		f.mu.Lock()
		defer f.mu.Unlock()
		return f.closeCode != 0
	}, 5*time.Second, time.Millisecond, "the close handshake has begun")

	r, err := h.Reserve(h.ctx, identity(hh, m, "s"))
	require.NoError(t, err, "the member's place and the instance's are free")
	r.Release()
	assert.False(t, f.isClosed(), "while the close is still unanswered")
	assert.InDelta(t, 0, testutil.ToFloat64(h.metrics.connections), 0)

	code, _ := f.waitClosed(t)
	assert.Equal(t, websocket.StatusNormalClosure, code)
	assert.True(t, f.wasSevered(), "cut")
	assert.GreaterOrEqual(t, time.Since(start), h.grace, "once the grace is over")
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
// session that is gone ends the connection with session.ended.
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
	ticks := eventstest.NewTicks()
	h := newTestHub(t, Config{CheckTicker: ticks.Ticker}, check)
	id := identity(uuid.New(), uuid.New(), "s")
	f := h.open(t, id)

	ticks.Wait(t, 1)
	ticks.Tick(t)
	ticks.Tick(t)
	require.Eventually(t, func() bool { mu.Lock(); defer mu.Unlock(); return len(seen) >= 3 }, 5*time.Second, time.Millisecond)
	mu.Lock()
	assert.Equal(t, id, seen[0], "checked as the connection's member and session")
	mu.Unlock()
	assert.False(t, f.isClosed())

	mu.Lock()
	answer = auth.ErrNotSignedIn
	mu.Unlock()
	ticks.Tick(t)
	assert.Equal(t, TypeSessionEnded, f.next(t).Type)
	code, _ := f.waitClosed(t)
	assert.Equal(t, websocket.StatusNormalClosure, code)
}

// A session check that fails for another reason than the session being
// gone is tried again; three in a row close the connection without
// session.ended, so that the browser reconnects and the handshake decides.
// A success starts the count again. Each run of failures is one Error.
func TestASessionCheckThatKeepsFailingClosesTheConnection(t *testing.T) {
	down := errors.New("database down")
	var (
		mu      sync.Mutex
		answers = []error{nil, nil, down, down, nil, down, down, nil, down, down, down}
	)
	check := func(context.Context) error {
		mu.Lock()
		defer mu.Unlock()
		if len(answers) == 0 {
			return nil
		}
		a := answers[0]
		answers = answers[1:]
		return a
	}
	ticks := eventstest.NewTicks()
	h := newTestHub(t, Config{CheckTicker: ticks.Ticker}, check)
	f := h.open(t, identity(uuid.New(), uuid.New(), "s"))

	ticks.Wait(t, 1)
	for i := 0; i < 20 && !f.isClosed(); i++ {
		ticks.Tick(t)
	}
	code, cut := f.waitClosed(t)
	assert.Equal(t, websocket.StatusInternalError, code)
	assert.False(t, cut, "closed with a close frame")
	mu.Lock()
	assert.Empty(t, answers, "closed at the third failure in a row, not before")
	mu.Unlock()
	f.nothingMore(t) // no session.ended

	require.Eventually(t, func() bool { return len(h.logs.Find("live connection closed")) == 1 }, 5*time.Second, time.Millisecond)
	closed := h.logs.One("live connection closed")
	assert.Equal(t, "INFO", closed.Level)
	assert.Equal(t, "session_check_failed", closed.Str(keyCloseReason))
	failed := h.logs.Find("live session check failed")
	assert.Len(t, failed, 3, "one Error per run of failures")
	for _, l := range failed {
		assert.Equal(t, "ERROR", l.Level)
	}
}

// A session.ended stuck behind a write that hangs still frees the places
// once the hub's grace is over, not when the write gives up.
func TestASessionEndedBehindAHungWriteFreesThePlaceWithinTheGrace(t *testing.T) {
	h := newTestHub(t, Config{MaxConnectionsPerMember: 1}, nil)
	h.grace = 100 * time.Millisecond
	hh, m := uuid.New(), uuid.New()
	f := newFakeSocket()
	f.hold = make(chan struct{})
	t.Cleanup(func() { close(f.hold) })
	h.openSocket(t, identity(hh, m, "s"), f)
	<-f.writing // hello is being written, and hangs
	h.Publish(h.ctx, ToSession(hh, m, []byte("s")), Message{Type: TypeSessionEnded})
	require.Eventually(t, func() bool {
		r, err := h.Reserve(h.ctx, identity(hh, m, "s"))
		if err == nil {
			r.Release()
		}
		return err == nil
	}, 2*time.Second, time.Millisecond, "the place is free once the grace is over")
}

// A session check has its own timeout, shorter than the interval, and does
// not hold the pings back: a check that hangs until it times out leaves the
// connection pinged meanwhile.
func TestASlowSessionCheckDoesNotDelayThePings(t *testing.T) {
	deadlines := make(chan time.Duration, 1)
	release := make(chan struct{})
	var calls atomic.Int32
	check := func(ctx context.Context) error {
		if calls.Add(1) == 1 {
			return nil // handshake
		}
		dl, ok := ctx.Deadline()
		if ok {
			deadlines <- time.Until(dl)
		}
		select {
		case <-release:
			return nil
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	ticks := eventstest.NewTicks()
	h := newTestHub(t, Config{CheckTicker: ticks.Ticker, PingInterval: 5 * time.Millisecond, SessionCheckInterval: time.Minute}, check)
	f := h.open(t, identity(uuid.New(), uuid.New(), "s"))

	ticks.Wait(t, 1)
	ticks.Tick(t)
	select {
	case d := <-deadlines:
		assert.LessOrEqual(t, d, 10*time.Second, "half the interval, at most 10s")
		assert.Greater(t, d, 5*time.Second)
	case <-time.After(5 * time.Second):
		t.Fatal("no check with a deadline")
	}
	pinged := f.pings.Load()
	require.Eventually(t, func() bool { return f.pings.Load() >= pinged+3 }, 5*time.Second, time.Millisecond,
		"pinged while the check is under way")
	close(release)
	assert.False(t, f.isClosed())
}

// A write that fails, because the browser went away, is normal: the
// connection is cut and its closing line says why, and nothing is logged
// at Error.
func TestAWriteThatFailsIsNotAnError(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	hh, m := uuid.New(), uuid.New()
	f := h.open(t, identity(hh, m, "s"))
	f.mu.Lock()
	f.writeErr = errors.New("broken pipe")
	f.mu.Unlock()
	h.Publish(h.ctx, ToMember(hh, m), Message{Type: TypeMeUpdated, Payload: 1})

	_, cut := f.waitClosed(t)
	assert.True(t, cut, "cut off without a close handshake")
	require.Eventually(t, func() bool { return len(h.logs.Find("live connection closed")) == 1 }, 5*time.Second, time.Millisecond)
	closed := h.logs.One("live connection closed")
	assert.Equal(t, "INFO", closed.Level)
	assert.Equal(t, "write_failed", closed.Str(keyCloseReason))
	assert.Empty(t, h.logs.AtLevel("ERROR"))
	assert.InDelta(t, 0, testutil.ToFloat64(h.metrics.delivered.WithLabelValues(string(TypeMeUpdated))), 0)
}

// only returns the hub's one open connection.
func (h testHub) only(t *testing.T) *conn {
	t.Helper()
	h.mu.Lock()
	defer h.mu.Unlock()
	var found []*conn
	for _, hc := range h.households {
		for c := range hc.conns {
			found = append(found, c)
		}
	}
	require.Len(t, found, 1)
	return found[0]
}

// Once a connection is stopped, its writer starts no other write, however
// many messages are still queued: the write in progress ends, then the
// connection closes. (Repeated, since a stop and a queued message ready at
// once used to be picked at random.)
func TestAStoppedWriterStartsNoOtherWrite(t *testing.T) {
	for i := range 20 {
		h := newTestHub(t, Config{}, nil)
		hh, m := uuid.New(), uuid.New()
		f := newFakeSocket()
		f.hold = make(chan struct{})
		h.openSocket(t, identity(hh, m, "s"), f)
		<-f.writing // hello is being written
		for j := range 3 {
			h.Publish(h.ctx, ToMember(hh, m), Message{Type: TypeMeUpdated, Payload: j})
		}
		h.only(t).stop(reasonShutdown)
		close(f.hold)

		code, _ := f.waitClosed(t)
		assert.Equal(t, websocket.StatusGoingAway, code)
		assert.Equal(t, TypeHello, f.next(t).Type, "the write in progress ends")
		assert.Empty(t, f.written, "round %d: nothing written after the stop", i)
	}
}

// A client that reads nothing does not hold the shutdown back beyond the
// hub's grace: neither a write in progress nor a close handshake that
// hangs, including one that began before the shutdown.
func TestShutdownDoesNotWaitOnAStuckClient(t *testing.T) {
	for name, stuck := range map[string]func(h testHub) *fakeSocket{
		"a write that hangs": func(h testHub) *fakeSocket {
			f := newFakeSocket()
			f.block = true
			f.hangClose = true
			h.openSocket(t, identity(uuid.New(), uuid.New(), "s"), f)
			<-f.writing // hello is being written
			return f
		},
		"a close handshake that hangs": func(h testHub) *fakeSocket {
			hh, m := uuid.New(), uuid.New()
			f := newFakeSocket()
			f.hangClose = true
			h.openSocket(t, identity(hh, m, "s"), f)
			h.Publish(h.ctx, ToSession(hh, m, []byte("s")), Message{Type: TypeSessionEnded})
			require.Eventually(t, func() bool {
				f.mu.Lock()
				defer f.mu.Unlock()
				return f.closeCode != 0
			}, 5*time.Second, time.Millisecond, "the close handshake has begun")
			return f
		},
	} {
		t.Run(name, func(t *testing.T) {
			h := newTestHub(t, Config{}, nil)
			h.grace = 300 * time.Millisecond
			f := stuck(h)

			start := time.Now()
			stopped := make(chan struct{})
			go func() {
				defer close(stopped)
				h.stop()
			}()
			select {
			case <-stopped:
			case <-time.After(5 * time.Second):
				t.Fatal("the shutdown waited on the stuck client")
			}
			// The grace covers the write and the close together: not a
			// grace for each, one after the other.
			assert.Less(t, time.Since(start), h.grace*3/2)
			assert.True(t, f.isClosed())
			assert.InDelta(t, 0, testutil.ToFloat64(h.metrics.connections), 0)
		})
	}
}

// The instance holds at most live.max-connections connections, all
// households together, reserved ones included; one more is refused with
// ErrFull. Refusals are logged at Warn at most once a minute, with how many
// there were.
func TestTheInstanceLimit(t *testing.T) {
	h := newTestHub(t, Config{MaxConnections: 2}, nil)
	now := time.Date(2026, 12, 6, 10, 0, 0, 0, time.UTC)
	h.now = func() time.Time { return now }
	reserved, err := h.Reserve(h.ctx, identity(uuid.New(), uuid.New(), "a"))
	require.NoError(t, err)
	open := h.open(t, identity(uuid.New(), uuid.New(), "b"))

	full := uuid.New()
	for range 3 {
		_, err = h.Reserve(h.ctx, identity(full, uuid.New(), "c"))
		require.ErrorIs(t, err, ErrFull)
	}
	warn := h.logs.One("live connections at the instance limit: refused")
	assert.Equal(t, "WARN", warn.Level)
	assert.InDelta(t, 1, warn.Attrs[observability.KeyCount], 0)
	assert.InDelta(t, 2, warn.Attrs[keyLimit], 0)
	h.mu.Lock()
	assert.NotContains(t, h.households, full, "a refusal leaves nothing behind")
	h.mu.Unlock()

	now = now.Add(time.Minute)
	_, err = h.Reserve(h.ctx, identity(full, uuid.New(), "c"))
	require.ErrorIs(t, err, ErrFull)
	warns := h.logs.Find("live connections at the instance limit: refused")
	require.Len(t, warns, 2, "a minute on, the next refusal is logged")
	assert.InDelta(t, 3, warns[1].Attrs[observability.KeyCount], 0, "with the two held back")

	// A released place, and a closed connection's, are free again.
	reserved.Release()
	again, err := h.Reserve(h.ctx, identity(full, uuid.New(), "c"))
	require.NoError(t, err)
	_, err = h.Reserve(h.ctx, identity(full, uuid.New(), "c"))
	require.ErrorIs(t, err, ErrFull)
	open.frames <- errors.New("gone")
	open.waitClosed(t)
	require.Eventually(t, func() bool {
		r, err := h.Reserve(h.ctx, identity(full, uuid.New(), "d"))
		if err == nil {
			r.Release()
		}
		return err == nil
	}, 5*time.Second, time.Millisecond, "the closed connection's place is free")
	again.Release()
	h.mu.Lock()
	assert.Zero(t, h.total)
	h.mu.Unlock()
}

// A member holds at most the configured number of connections; a place is
// given back when its connection closes, or when it is released unused.
func TestTheConnectionLimitPerMember(t *testing.T) {
	h := newTestHub(t, Config{MaxConnectionsPerMember: 2}, nil)
	hh, m := uuid.New(), uuid.New()
	first := h.open(t, identity(hh, m, "s"))
	unused, err := h.Reserve(h.ctx, identity(hh, m, "s"))
	require.NoError(t, err)
	_, err = h.Reserve(h.ctx, identity(hh, m, "s"))
	require.ErrorIs(t, err, ErrTooManyConnections)

	// Another member of the household, or of another household, is not
	// held back.
	_, err = h.Reserve(h.ctx, identity(hh, uuid.New(), "x"))
	require.NoError(t, err)
	_, err = h.Reserve(h.ctx, identity(uuid.New(), m, "x"))
	require.NoError(t, err)

	unused.Release()
	unused.Release()
	second, err := h.Reserve(h.ctx, identity(hh, m, "s"))
	require.NoError(t, err)
	_, err = h.Reserve(h.ctx, identity(hh, m, "s"))
	require.ErrorIs(t, err, ErrTooManyConnections)

	first.frames <- errors.New("gone")
	first.waitClosed(t)
	require.Eventually(t, func() bool {
		r, err := h.Reserve(h.ctx, identity(hh, m, "s"))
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
	pending, err := h.Reserve(h.ctx, identity(uuid.New(), uuid.New(), "c"))
	require.NoError(t, err)

	h.stop()
	for _, f := range []*fakeSocket{a, b} {
		code, _ := f.waitClosed(t)
		assert.Equal(t, websocket.StatusGoingAway, code)
	}
	// A reservation that never started upgrading is refused and released.
	_, err = pending.begin(h.ctx)
	require.ErrorIs(t, err, ErrStopped)
	assert.Zero(t, h.total)
	_, err = h.Reserve(h.ctx, identity(uuid.New(), uuid.New(), "d"))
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
	res, err := h.Reserve(h.ctx, identity(hh, m, "secret-session-key"))
	require.NoError(t, err)
	ctx, err = res.begin(auth.With(ctx, identity(hh, m, "secret-session-key")))
	require.NoError(t, err)
	h.serve(ctx, res, f)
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
