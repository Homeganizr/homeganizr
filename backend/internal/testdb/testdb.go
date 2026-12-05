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
// URL. Outside CI the test is skipped when no server answers: storage tests
// need a real PostgreSQL (`mise run db:up`). With CI=true (GitHub Actions sets
// it) a missing or unreachable server fails the test instead, so CI can never
// pass by skipping.
func New(t *testing.T) string {
	t.Helper()
	adminURL := os.Getenv(EnvURL)
	if adminURL == "" {
		unavailable(t, "%s is not set: start PostgreSQL with `mise run db:up`", EnvURL)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	admin, err := pgx.Connect(ctx, adminURL)
	if err != nil {
		unavailable(t, "PostgreSQL is not reachable (`mise run db:up`): %v", err)
	}

	var suffix [6]byte
	_, err = rand.Read(suffix[:])
	require.NoError(t, err)
	name := "hz_test_" + hex.EncodeToString(suffix[:])
	_, err = admin.Exec(ctx, "CREATE DATABASE "+pgx.Identifier{name}.Sanitize())
	require.NoError(t, err)
	t.Cleanup(func() {
		ctx := context.WithoutCancel(t.Context())
		defer func() {
			if err := admin.Close(ctx); err != nil {
				t.Logf("closing the admin connection: %v", err)
			}
		}()
		drop := "DROP DATABASE IF EXISTS " + pgx.Identifier{name}.Sanitize() + " WITH (FORCE)"
		if _, err := admin.Exec(ctx, drop); err != nil {
			// Not a failure of the test: the database is left behind, named
			// hz_test_*, for the operator to drop.
			t.Logf("dropping test database %s: %v", name, err)
		}
	})

	u, err := url.Parse(adminURL)
	require.NoError(t, err)
	u.Path = "/" + name
	return u.String()
}

// unavailable skips the test, or fails it when CI=true.
func unavailable(t *testing.T, format string, args ...any) {
	t.Helper()
	if os.Getenv("CI") == "true" {
		t.Fatalf("CI requires PostgreSQL: "+format, args...)
	}
	t.Skipf(format, args...)
}
