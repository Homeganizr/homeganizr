package main

import (
	"bytes"
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

// A removal deletes a member's sessions while the hourly sweep deletes the
// expired ones. The sweep must never wait on a session row a removal holds,
// because the removal holds others and the two can wait on each other, which
// PostgreSQL answers by cancelling one of them. The sweep takes what it can
// and leaves the held row to the removal.
func TestTheSweepDoesNotWaitOnASessionARemovalHolds(t *testing.T) {
	adminURL, appURL := testdb.Migrated(t)
	ctx := t.Context()

	admin, err := pgx.Connect(ctx, adminURL)
	require.NoError(t, err)
	t.Cleanup(func() { _ = admin.Close(context.Background()) })

	household, owner, member := uuid.NewString(), uuid.NewString(), uuid.NewString()
	_, err = admin.Exec(ctx, `INSERT INTO households (id, time_zone) VALUES ($1, 'UTC')`, household)
	require.NoError(t, err)
	_, err = admin.Exec(ctx, `INSERT INTO members (id, household_id, name, colour, language, owner)
		VALUES ($1, $2, 'Owner', 'magenta', 'en', true)`, owner, household)
	require.NoError(t, err)
	_, err = admin.Exec(ctx, `INSERT INTO members (id, household_id, name, colour, language)
		VALUES ($1, $2, 'Kim', 'yellow', 'en')`, member, household)
	require.NoError(t, err)

	// Two expired sessions of that member. The held one sorts first, so a
	// sweep that walks the index meets it before the free one.
	held := bytes.Repeat([]byte{0x11}, 32)
	free := bytes.Repeat([]byte{0x22}, 32)
	for _, token := range [][]byte{held, free} {
		_, err = admin.Exec(ctx, `INSERT INTO sessions (token_hash, member_id, household_id, expires_at)
			VALUES ($1, $2, $3, now() - interval '1 hour')`, token, member, household)
		require.NoError(t, err)
	}

	// The removal's transaction holds one of the two rows, as a deletion in
	// flight does. It runs as the application role and names the session the
	// way a request would, because only that role's policy lets a session row
	// be locked; the table's owner can read but not lock one.
	app, err := pgx.Connect(ctx, appURL)
	require.NoError(t, err)
	t.Cleanup(func() { _ = app.Close(context.Background()) })
	removal, err := app.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = removal.Rollback(ctx) }()
	_, err = removal.Exec(ctx, `SELECT set_config('app.session_token_hash', encode($1, 'hex'), true)`, held)
	require.NoError(t, err)
	_, err = removal.Exec(ctx, `SELECT 1 FROM sessions WHERE token_hash = $1 FOR UPDATE`, held)
	require.NoError(t, err)

	// The sweep: it may not block on that row, and it still deletes the free
	// one.
	sweep, err := admin.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = sweep.Rollback(ctx) }()
	_, err = sweep.Exec(ctx, `SET LOCAL lock_timeout = '2s'`)
	require.NoError(t, err)
	var deleted int64
	err = sweep.QueryRow(ctx, `SELECT sweep_expired_sessions()`).Scan(&deleted)
	require.NoError(t, err, "the sweep waited for a session a removal holds; a removal and the sweep can then deadlock")
	require.EqualValues(t, 1, deleted, "the sweep deleted the expired session it could take")

	var stillThere int
	require.NoError(t, sweep.QueryRow(ctx, `SELECT count(*) FROM sessions WHERE token_hash = $1`, held).Scan(&stillThere))
	require.Equal(t, 1, stillThere, "the held session belongs to the removal, which has not committed")

	require.NoError(t, sweep.Commit(ctx))
}
