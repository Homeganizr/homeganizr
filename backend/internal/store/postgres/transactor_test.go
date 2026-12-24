package postgres

import (
	"context"
	"errors"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/pgversion"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func addSomeone(ctx context.Context) error {
	_, err := NewMemberRepository().Create(ctx, store.NewMember{ID: newID(), Name: "Rolled back", Colour: "sky", Language: "en", CreatedAt: at})
	return err
}

// No query outside a transaction, no nesting, and a failed or panicking
// function rolls back.
func TestTheTransactorRules(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	tx := NewTransactor(d.app)

	require.ErrorIs(t, addSomeone(t.Context()), ErrNoTransaction)
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		none := func(context.Context) error { return nil }
		assert.ErrorIs(t, tx.Do(ctx, none), ErrNestedTransaction)
		assert.ErrorIs(t, tx.DoSnapshot(ctx, none), ErrNestedTransaction)
		return nil
	}))
	boom := errors.New("boom")
	require.ErrorIs(t, d.in(t, func(ctx context.Context) error {
		require.NoError(t, addSomeone(ctx))
		return boom
	}), boom)
	assert.Panics(t, func() {
		_ = d.in(t, func(ctx context.Context) error {
			require.NoError(t, addSomeone(ctx))
			panic("boom")
		})
	})
	assert.Equal(t, 1, count(t, t.Context(), d.owner, `SELECT count(*) FROM members`))
}

// The lock-then-read pattern needs READ COMMITTED: a transaction of Do begins
// at that level whatever the server's default is.
func TestTransactionsRunAtReadCommitted(t *testing.T) {
	d := newTestDB(t)
	cfg, err := pgxpool.ParseConfig(d.appURL)
	require.NoError(t, err)
	cfg.ConnConfig.RuntimeParams["default_transaction_isolation"] = "repeatable read"
	pool, err := pgxpool.NewWithConfig(t.Context(), cfg)
	require.NoError(t, err)
	t.Cleanup(pool.Close)
	var level string
	require.NoError(t, pool.QueryRow(t.Context(), `SHOW default_transaction_isolation`).Scan(&level))
	require.Equal(t, "repeatable read", level, "the server default is changed for this pool")

	require.NoError(t, NewTransactor(pool).Do(t.Context(), func(ctx context.Context) error {
		return txOf(ctx).QueryRow(ctx, `SHOW transaction_isolation`).Scan(&level)
	}))
	assert.Equal(t, "read committed", level)
}

// A transaction whose context is cancelled while it runs is rolled back,
// whatever fn returns, and its connection goes back to the pool usable.
func TestTheTransactorRollsBackWhenTheContextIsCancelled(t *testing.T) {
	d := newTestDB(t)
	cfg := testPoolCfg
	cfg.MaxConns = 1 // the same connection serves the query afterwards
	one, err := NewPool(t.Context(), d.appURL, cfg)
	require.NoError(t, err)
	t.Cleanup(one.Close)

	for name, result := range map[string]func(ctx context.Context) error{
		"fn returns nil":       func(context.Context) error { return nil },
		"fn returns ctx.Err()": func(ctx context.Context) error { return ctx.Err() },
	} {
		t.Run(name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(t.Context())
			defer cancel()
			err := NewTransactor(one).Do(ctx, func(ctx context.Context) error {
				require.NoError(t, addSomeone(ctx))
				cancel()
				return result(ctx)
			})
			require.ErrorIs(t, err, context.Canceled)
			assert.Zero(t, count(t, t.Context(), one, `SELECT count(*) FROM members`), "rolled back, and the pool still serves")
		})
	}
}

func TestTheServerVersionIsChecked(t *testing.T) {
	d := newTestDB(t)
	require.NoError(t, CheckServerVersion(t.Context(), d.app), "the development and CI server is recent enough")
	assert.ErrorIs(t, pgversion.Check("140011"), pgversion.ErrTooOld)
	assert.NoError(t, pgversion.Check("150000"))
	assert.NoError(t, pgversion.Check("180007"))
	assert.Error(t, pgversion.Check("eighteen"))
}
