// Package testdb gives a test its own, empty PostgreSQL database.
package testdb

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"net/url"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/require"
)

// EnvURL names the variable holding the admin connection URL: any database of
// a PostgreSQL server the test may create databases on (mise sets it to the
// compose server).
const EnvURL = "HOMEGANIZR_DATABASE_URL"

// New creates a fresh database, drops it when the test ends and returns its
// URL. The test is skipped when no server answers: storage tests need a real
// PostgreSQL (`mise run db:up`) and CI has none yet.
func New(t *testing.T) string {
	t.Helper()
	adminURL := os.Getenv(EnvURL)
	if adminURL == "" {
		t.Skipf("%s is not set: start PostgreSQL with `mise run db:up`", EnvURL)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	admin, err := pgx.Connect(ctx, adminURL)
	if err != nil {
		t.Skipf("PostgreSQL is not reachable (`mise run db:up`): %v", err)
	}

	var suffix [6]byte
	_, err = rand.Read(suffix[:])
	require.NoError(t, err)
	name := "hz_test_" + hex.EncodeToString(suffix[:])
	_, err = admin.Exec(ctx, "CREATE DATABASE "+pgx.Identifier{name}.Sanitize())
	require.NoError(t, err)
	t.Cleanup(func() {
		defer func() { _ = admin.Close(context.WithoutCancel(t.Context())) }()
		drop := "DROP DATABASE IF EXISTS " + pgx.Identifier{name}.Sanitize() + " WITH (FORCE)"
		_, _ = admin.Exec(context.WithoutCancel(t.Context()), drop)
	})

	u, err := url.Parse(adminURL)
	require.NoError(t, err)
	u.Path = "/" + name
	return u.String()
}
