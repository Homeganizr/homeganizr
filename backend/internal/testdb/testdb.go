// Package testdb gives a test its own, empty PostgreSQL database, and the
// two connections the app uses on it: the migration role's (the admin, which
// creates the database and owns its tables) and the application role's.
package testdb

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"io"
	"net/url"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/migrate"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Variables the tests read. mise sets all three to the compose server; CI
// sets them to its own PostgreSQL service.
const (
	// EnvAdminURL names the admin connection URL: any database of a
	// PostgreSQL server the test may create databases on. It is the
	// migration role's URL.
	EnvAdminURL = "HOMEGANIZR_MIGRATE_DATABASE_URL"
	// EnvAppURL names the application role's connection URL. Only its user
	// and password are used, on the test's own database.
	EnvAppURL = "HOMEGANIZR_DATABASE_URL"
	// EnvAppRole names the application role migrations grant their rights to.
	EnvAppRole = "HOMEGANIZR_MIGRATE_APP_ROLE"
)

// DefaultAppRole is the application role's name when EnvAppRole is unset.
const DefaultAppRole = "homeganizr_app"

// New creates a fresh database, drops it when the test ends and returns its
// admin URL. Outside CI the test is skipped when no server answers: storage
// tests need a real PostgreSQL (`mise run db:up`). With CI=true (GitHub
// Actions sets it) a missing or unreachable server fails the test instead,
// so CI can never pass by skipping.
func New(t *testing.T) string {
	t.Helper()
	adminURL := os.Getenv(EnvAdminURL)
	if adminURL == "" {
		unavailable(t, "%s is not set: start PostgreSQL with `mise run db:up`", EnvAdminURL)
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

// AppRole is the application role's name.
func AppRole() string {
	if r := os.Getenv(EnvAppRole); r != "" {
		return r
	}
	return DefaultAppRole
}

// AppURL is the application role's URL for the database of adminURL: the
// admin URL with the user and password of EnvAppURL. The test is skipped
// (failed in CI) when EnvAppURL is unset or the role does not exist; `mise
// run db:up` creates it.
func AppURL(t *testing.T, adminURL string) string {
	t.Helper()
	appURL := os.Getenv(EnvAppURL)
	if appURL == "" {
		unavailable(t, "%s is not set: it names the application role", EnvAppURL)
	}
	app, err := url.Parse(appURL)
	require.NoError(t, err)
	u, err := url.Parse(adminURL)
	require.NoError(t, err)
	u.User = app.User
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	conn, err := pgx.Connect(ctx, u.String())
	if err != nil {
		unavailable(t, "cannot connect as the application role (`mise run db:up` creates it): %v", err)
	}
	require.NoError(t, conn.Close(ctx))
	return u.String()
}

// Migrated is New with every migration applied, as the admin, granting the
// application role its rights. It returns the admin URL and the
// application role's URL.
func Migrated(t *testing.T) (adminURL, appURL string) {
	t.Helper()
	adminURL = New(t)
	appURL = AppURL(t, adminURL)
	ctx := observability.WithLogger(t.Context(), logtest.Discard())
	require.NoError(t, migrate.Run(ctx, migrate.Config{DatabaseURL: adminURL, AppRole: AppRole()}, migrate.Up, io.Discard))
	return adminURL, appURL
}

// unavailable skips the test, or fails it when CI=true.
func unavailable(t *testing.T, format string, args ...any) {
	t.Helper()
	if os.Getenv("CI") == "true" {
		t.Fatalf("CI requires PostgreSQL: "+format, args...)
	}
	t.Skipf(format, args...)
}
