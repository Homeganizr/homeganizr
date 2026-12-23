package events

import (
	"context"
	"sync/atomic"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
)

// A panic in one of a connection's goroutines ends that connection alone, and
// its value, which may quote household content, reaches no log line. Without
// the recovery the test process itself ends.

const panicMarker = "SECRET-HOUSEHOLD-TITLE"

// panicked waits for the panic's line and checks what it carries.
func (h testHub) panicked(t *testing.T) {
	t.Helper()
	require.Eventually(t, func() bool { return len(h.logs.Find("panic in handler")) == 1 }, 5*time.Second, 5*time.Millisecond)
	line := h.logs.Find("panic in handler")[0]
	assert.Equal(t, "string", line.Str("panic_type"))
	assert.NotContains(t, h.logs.Text(), panicMarker)
}

// survives checks that the hub still delivers to other, and that id's one
// place was given back.
func (h testHub) survives(t *testing.T, id, other int, sockets []*fakeSocket, ids []uuidPair) {
	t.Helper()
	res, err := h.Reserve(h.ctx, identity(ids[id].household, ids[id].member, "again"))
	require.NoError(t, err, "the place is free")
	res.Release()
	h.Publish(h.ctx, ToHousehold(ids[other].household), Message{Type: TypeTasksChanged})
	assert.Equal(t, TypeTasksChanged, sockets[other].next(t).Type)
}

type uuidPair struct{ household, member uuid.UUID }

func TestAPanicInAConnectionEndsThatConnectionAlone(t *testing.T) {
	for _, where := range []string{"read", "write", "ping"} {
		t.Run(where, func(t *testing.T) {
			pings := make(chan time.Time)
			h := newTestHub(t, Config{
				MaxConnectionsPerMember: 1,
				PingTicker:              func(time.Duration) (<-chan time.Time, func()) { return pings, func() {} },
			}, nil)
			ids := []uuidPair{{uuid.New(), uuid.New()}, {uuid.New(), uuid.New()}}
			other := h.open(t, identity(ids[1].household, ids[1].member, "b"))
			f := newFakeSocket()
			switch where {
			case "read":
				f.panicIn = where
				h.openSocket(t, identity(ids[0].household, ids[0].member, "a"), f)
			case "write":
				h.openSocket(t, identity(ids[0].household, ids[0].member, "a"), f)
				f.next(t)
				f.mu.Lock()
				f.panicIn = where
				f.mu.Unlock()
				h.Publish(h.ctx, ToHousehold(ids[0].household), Message{Type: TypeTasksChanged})
			case "ping":
				h.openSocket(t, identity(ids[0].household, ids[0].member, "a"), f)
				f.mu.Lock()
				f.panicIn = where
				f.mu.Unlock()
				// The other connection shares the channel: it may take a tick.
				require.Eventually(t, func() bool {
					select {
					case pings <- time.Now():
					default:
					}
					return f.pings.Load() > 0
				}, 5*time.Second, time.Millisecond)
			}
			f.waitClosed(t)
			h.panicked(t)
			h.survives(t, 0, 1, []*fakeSocket{nil, other}, ids)
			// Nothing is left of its write: a removal does not wait for it.
			finish, err := h.PauseMemberDelivery(t.Context(), ids[0].household, ids[0].member)
			require.NoError(t, err)
			finish(false)
			h.stop()
		})
	}
}

func TestAPanicInASessionCheckEndsThatConnectionAlone(t *testing.T) {
	// The first or the second check of member a panics: at the upgrade, or
	// on the timer.
	for _, tt := range []struct {
		name string
		at   int32
	}{{"at the upgrade", 1}, {"on the timer", 2}} {
		t.Run(tt.name, func(t *testing.T) {
			ids := []uuidPair{{uuid.New(), uuid.New()}, {uuid.New(), uuid.New()}}
			ticks := make(chan time.Time)
			var calls atomic.Int32
			h := newTestHub(t, Config{
				MaxConnectionsPerMember: 1,
				CheckTicker:             func(time.Duration) (<-chan time.Time, func()) { return ticks, func() {} },
			}, func(ctx context.Context) error {
				if id, _ := auth.From(ctx); id.MemberID == ids[0].member && calls.Add(1) == tt.at {
					panic(panicMarker)
				}
				return nil
			})
			other := h.open(t, identity(ids[1].household, ids[1].member, "b"))
			f := newFakeSocket()
			h.openSocket(t, identity(ids[0].household, ids[0].member, "a"), f)
			if tt.at == 1 {
				code, _ := f.waitClosed(t)
				assert.Equal(t, websocket.StatusInternalError, code)
			} else {
				// The other connection shares the channel: it may take a tick.
				require.Eventually(t, func() bool {
					select {
					case ticks <- time.Now():
					default:
					}
					return f.isClosed()
				}, 5*time.Second, time.Millisecond)
				_, cut := f.waitClosed(t)
				assert.True(t, cut)
			}
			h.panicked(t)
			h.survives(t, 0, 1, []*fakeSocket{nil, other}, ids)
			h.stop()
		})
	}
}

// A panic while the connection is being opened, before any goroutine of its
// own exists, cuts the socket and gives its place back.
func TestAPanicWhileAConnectionOpensFreesItsPlace(t *testing.T) {
	h := newTestHub(t, Config{MaxConnectionsPerMember: 1}, nil)
	ids := []uuidPair{{uuid.New(), uuid.New()}, {uuid.New(), uuid.New()}}
	other := h.open(t, identity(ids[1].household, ids[1].member, "b"))
	f := newFakeSocket()
	f.panicIn = "limit"
	h.openSocket(t, identity(ids[0].household, ids[0].member, "a"), f)
	assert.True(t, f.wasSevered())
	h.panicked(t)
	h.survives(t, 0, 1, []*fakeSocket{nil, other}, ids)
	h.stop()
}

// Cutting a connection whose close hangs happens on a timer's goroutine.
func TestAPanicInATimerIsRecovered(t *testing.T) {
	h := newTestHub(t, Config{}, nil)
	h.grace = 10 * time.Millisecond
	f := h.open(t, identity(uuid.New(), uuid.New(), "a"))
	f.mu.Lock()
	f.hangClose, f.panicIn = true, "cut"
	f.mu.Unlock()
	h.stop()
	h.panicked(t)
}
