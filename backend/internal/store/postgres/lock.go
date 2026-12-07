package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// boundedLock runs lock, a call that takes one of the household's advisory
// locks, waiting at most wait for it; past that it returns busy.
//
// Only the wait for that lock is bounded: the timeout is set (local to the
// transaction) for the lock call and put back right after, so a later wait
// (a row or index wait behind another request) is not cut short, and a 55P03
// there cannot surface as an unmapped 500.
func boundedLock(ctx context.Context, q *gen.Queries, wait time.Duration, busy error, lock func() error) error {
	previous, err := q.GetLockTimeout(ctx)
	if err != nil {
		return err
	}
	if err := q.SetLockTimeout(ctx, fmt.Sprintf("%dms", wait.Milliseconds())); err != nil {
		return err
	}
	err = lock()
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "55P03" { // lock_not_available
		return busy
	}
	if err != nil {
		return err
	}
	return q.SetLockTimeout(ctx, previous)
}
