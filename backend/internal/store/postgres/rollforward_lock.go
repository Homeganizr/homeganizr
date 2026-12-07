package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// errNestedHold: RollForwardLock.Hold was called inside another Hold.
var errNestedHold = errors.New("roll-forward lock asked for while holding one")

// Acquirer hands out one connection of the pool for a while.
type Acquirer interface {
	Acquire(ctx context.Context) (*pgxpool.Conn, error)
}

// RollForwardLock is the household's roll-forward lock (store.RollForwardLock):
// a session-level advisory lock, held on one connection taken from the pool
// for the length of Hold. Transactor and IdentityTransactor run every
// transaction opened inside Hold on that connection, so a holder never
// waits for a second connection while it holds one, and between its
// transactions it is idle, not idle in a transaction.
type RollForwardLock struct {
	db   Acquirer
	wait time.Duration // how long Hold waits for another holder
	poll time.Duration // how often it asks again meanwhile
}

// NewRollForwardLock returns the roll-forward lock over db (the pool).
func NewRollForwardLock(db Acquirer) *RollForwardLock {
	return &RollForwardLock{db: db, wait: rollForwardLockWait, poll: 20 * time.Millisecond}
}

// releaseWait bounds giving a connection back clean: the unlock at the end
// of Hold and the rollback of a transaction that did not commit run even
// when the caller's context has ended, but for at most this long. Past it
// the connection is closed (pgx closes it when a query's context expires),
// and the pool destroys it instead of keeping it: a database that stopped
// answering cannot keep a connection out of the pool, and so cannot hang
// the pool's Close at shutdown.
const releaseWait = 5 * time.Second

// rollForwardLockWait is how long a caller waits for another to finish
// bringing the household's tasks up to date, as tasksLockWait.
const rollForwardLockWait = 2 * time.Second

type connKey struct{}

// pinnedConn is the connection a Hold in ctx runs on, if any.
func pinnedConn(ctx context.Context) (*pgxpool.Conn, bool) {
	c, ok := ctx.Value(connKey{}).(*pgxpool.Conn)
	return c, ok
}

// Hold runs fn holding the context's household's roll-forward lock. It asks
// for the lock without waiting in the database, again every poll, for at
// most wait; past that it returns store.ErrTasksBusy. The lock is given back
// when fn returns, whatever it returns, within releaseWait. When that
// cannot be confirmed, or asking for the lock failed, the connection is
// closed instead of going back to the pool: ending the session gives back
// every lock it held.
func (l *RollForwardLock) Hold(ctx context.Context, fn func(ctx context.Context) error) (err error) {
	id, ok := tenant.From(ctx)
	if !ok {
		return ErrNoTenant
	}
	if _, open := ctx.Value(txKey{}).(*txScope); open {
		return ErrNestedTransaction
	}
	if _, held := pinnedConn(ctx); held {
		return errNestedHold
	}
	conn, err := l.db.Acquire(ctx)
	if err != nil {
		return fmt.Errorf("acquire a connection: %w", err)
	}
	q := gen.New(conn)
	key := id.String()
	locked, clean := false, true
	defer func() {
		after, cancel := context.WithTimeout(context.WithoutCancel(ctx), releaseWait)
		defer cancel()
		if locked {
			freed, uerr := q.UnlockRollForward(after, key)
			clean = clean && uerr == nil && freed
		}
		if !clean {
			_ = conn.Conn().Close(after) // a closed connection is destroyed on release
		}
		conn.Release()
	}()
	deadline := time.Now().Add(l.wait)
	for {
		got, err := q.TryLockRollForward(ctx, key)
		if err != nil {
			clean = false // the answer was lost: the session may hold the lock
			return fmt.Errorf("ask for the roll-forward lock: %w", err)
		}
		if got {
			locked = true
			break
		}
		left := time.Until(deadline)
		if left <= 0 {
			return store.ErrTasksBusy
		}
		timer := time.NewTimer(min(l.poll, left))
		select {
		case <-timer.C:
		case <-ctx.Done():
			timer.Stop()
			return ctx.Err()
		}
	}
	return fn(context.WithValue(ctx, connKey{}, conn))
}
