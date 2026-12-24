package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// Programming errors, never a request's fault.
var (
	// ErrNoTransaction: a repository method ran outside any transaction.
	ErrNoTransaction = errors.New("repository call outside a transaction")
	// ErrNestedTransaction: a transaction was asked for inside another.
	ErrNestedTransaction = errors.New("transaction asked for inside another transaction")
)

// Beginner opens transactions: the connection pool.
type Beginner interface {
	BeginTx(ctx context.Context, opts pgx.TxOptions) (pgx.Tx, error)
}

// Transactor opens the transactions the repositories work in: it puts the
// transaction in the context, where they find it.
//
// It also holds a request to the session it was identified with, for as long
// as the request's work lasts: see endsWithSessionCheck.
type Transactor struct {
	db  Beginner
	now func() time.Time
}

// TransactorOption configures a Transactor.
type TransactorOption func(*Transactor)

// WithClock sets the clock the session check reads: the one the services use
// for the session's own ends, so that a session is judged on the same time
// when it is renewed and when a request is held to it. Without it, the real
// clock.
func WithClock(now func() time.Time) TransactorOption {
	return func(t *Transactor) { t.now = now }
}

// NewTransactor returns the transactor over db (the pool).
func NewTransactor(db Beginner, opts ...TransactorOption) *Transactor {
	t := &Transactor{db: db, now: time.Now}
	for _, o := range opts {
		o(t)
	}
	return t
}

// Do runs fn in a transaction, and commits when fn returns nil; otherwise, or
// if fn panics, it rolls back. For a request identified with a session, the
// transaction ends with the check that the session is still on, and rolls
// back with auth.ErrNotSignedIn when it is not.
func (t *Transactor) Do(ctx context.Context, fn func(ctx context.Context) error) error {
	return t.run(ctx, pgx.TxOptions{IsoLevel: pgx.ReadCommitted}, fn)
}

// DoSnapshot runs fn as Do does, in a read-only transaction at REPEATABLE
// READ: every statement in it sees the database as it was at one moment
// (when its first statement ran), whatever other transactions commit
// meanwhile, where each statement of Do's READ COMMITTED transaction sees
// its own moment. For a read made of several statements whose answers must
// agree. A write in it fails. A read-only transaction at this level is never
// refused for a serialization failure.
func (t *Transactor) DoSnapshot(ctx context.Context, fn func(ctx context.Context) error) error {
	return t.run(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly}, fn)
}

type txKey struct{}

// rollbackWait bounds the rollback of a transaction that did not commit: it
// runs even when the caller's context has ended, but for at most this long.
// Past it the connection is closed (pgx closes it when a query's context
// expires) and the pool destroys it: a database that stopped answering cannot
// keep a connection out of the pool, and so cannot hang the pool's Close at
// shutdown.
const rollbackWait = 5 * time.Second

func (t *Transactor) run(ctx context.Context, opts pgx.TxOptions, fn func(ctx context.Context) error) (err error) {
	if ctx.Value(txKey{}) != nil {
		return ErrNestedTransaction
	}
	tx, err := t.db.BeginTx(ctx, opts)
	if err != nil {
		return fmt.Errorf("begin transaction: %w", err)
	}
	committed := false
	defer func() {
		if committed {
			return
		}
		after, cancel := context.WithTimeout(context.WithoutCancel(ctx), rollbackWait)
		defer cancel()
		if rerr := tx.Rollback(after); rerr != nil && !errors.Is(rerr, pgx.ErrTxClosed) && err == nil {
			err = fmt.Errorf("roll back transaction: %w", rerr)
		}
	}()
	if err := fn(context.WithValue(ctx, txKey{}, tx)); err != nil {
		return err
	}
	if err := endsWithSessionCheck(ctx, tx, t.now()); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		if !errors.Is(err, pgx.ErrTxCommitRollback) && !pgconn.SafeToRetry(err) {
			return fmt.Errorf("%w: %w", store.ErrCommitOutcomeUnknown, err)
		}
		return fmt.Errorf("commit transaction: %w", err)
	}
	committed = true
	return nil
}

// endsWithSessionCheck is the last statement of the work done for a request
// identified with a session, before the commit: the session must still be
// on, or the work is rolled back and the request is not signed in
// (auth.ErrNotSignedIn). A request is identified when it arrives, which can
// be well before its work is done (a slow body, a wait on the member's row);
// without this, a session ended meanwhile (signed out, its device removed,
// everywhere else, a new password, the member removed) would still act.
//
// How it holds, by what the transaction did:
//   - It wrote nothing (no transaction id is assigned yet): one plain look.
//     A read is ordered where it reads; one that read after the session's
//     end finds no row and is refused, and one that read before has had no
//     effect to undo.
//   - It wrote (or locked a row): the session's row is taken FOR KEY SHARE,
//     which a deletion of that row conflicts with, and is held until commit
//     a moment later. An ending of the session either committed before
//     (no row is found: rolled back) or waits for this commit (the work is
//     ordered before the ending). A renewal's update does not conflict with
//     it. A snapshot transaction is read-only, so for it the plain look is
//     what runs.
//
// The check is last so that it follows the lock order of
// db/queries/devices.sql (the member's row, the devices, the sessions): nothing is taken after it,
// and what it waits for, a deletion of the session by a flow that locked the
// member and the devices first, never waits for anything this transaction
// holds.
//
// Work that ends or replaces its own session opts out
// (auth.WithoutSessionGuard); an agent's access token is not a session.
func endsWithSessionCheck(ctx context.Context, tx pgx.Tx, now time.Time) error {
	key, guarded := auth.SessionGuarded(ctx)
	if !guarded {
		return nil
	}
	q := gen.New(tx)
	bornAfter := now.Add(-auth.SessionMaxLife)
	state, err := q.CheckSessionLive(ctx, gen.CheckSessionLiveParams{TokenHash: key, Now: now, BornAfter: bornAfter})
	if err != nil {
		return fmt.Errorf("check the session: %w", err)
	}
	if !state.Live {
		return auth.ErrNotSignedIn
	}
	if !state.Wrote {
		return nil
	}
	if _, err := q.HoldSessionLive(ctx, gen.HoldSessionLiveParams{TokenHash: key, Now: now, BornAfter: bornAfter}); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return auth.ErrNotSignedIn
		}
		return fmt.Errorf("hold the session: %w", err)
	}
	return nil
}
