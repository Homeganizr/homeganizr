package postgres

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/testdb"
)

// The repositories are tested against a real PostgreSQL, connected as the
// application role, the way serve connects.

var testPoolCfg = PoolConfig{
	MaxConns:                 4,
	MaxConnLifetime:          time.Minute,
	StatementTimeout:         5 * time.Second,
	IdleInTransactionTimeout: 5 * time.Second,
}

// at is when the tests' rows are made.
var at = time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)

// testDB is a migrated database, with a pool for the application role and one
// for the owner role, which tests arrange and look at rows with.
type testDB struct {
	ownerURL, appURL string
	app, owner       *pgxpool.Pool
}

func newTestDB(t *testing.T) testDB {
	t.Helper()
	ownerURL, appURL := testdb.Migrated(t)
	pool := func(url string) *pgxpool.Pool {
		p, err := NewPool(t.Context(), url, testPoolCfg)
		require.NoError(t, err)
		t.Cleanup(p.Close)
		return p
	}
	return testDB{ownerURL: ownerURL, appURL: appURL, app: pool(appURL), owner: pool(ownerURL)}
}

// in runs fn in a transaction of the application role.
func (d testDB) in(t *testing.T, fn func(ctx context.Context) error) error {
	t.Helper()
	return NewTransactor(d.app).Do(t.Context(), fn)
}

// txOf is the transaction ctx carries, for the statements of a test.
func txOf(ctx context.Context) pgx.Tx {
	return ctx.Value(txKey{}).(pgx.Tx) //nolint:forcetypeassert // a test's context
}

// exec runs a statement as the owner role.
func (d testDB) exec(t *testing.T, sql string, args ...any) {
	t.Helper()
	_, err := d.owner.Exec(t.Context(), sql, args...)
	require.NoError(t, err)
}

// household creates the household with its owner, Home and the owner's
// credentials, and returns the owner's id.
func (d testDB) household(t *testing.T, email string) uuid.UUID {
	t.Helper()
	member := newID()
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		if err := NewHouseholdRepository().Create(ctx, store.Household{TimeZone: "Europe/Paris", CreatedAt: at}); err != nil {
			return err
		}
		if _, err := NewMemberRepository().Create(ctx, store.NewMember{ID: member, Name: "Sam", Colour: "magenta", Language: "en", Owner: true, CreatedAt: at}); err != nil {
			return err
		}
		if _, err := NewPlaceRepository().CreateHome(ctx, newID(), "Home", "home", at); err != nil {
			return err
		}
		return NewCredentialRepository().Create(ctx, store.Credential{MemberID: member, Email: email, PasswordHash: "$argon2id$x"}, at)
	}))
	return member
}

func pgCode(err error) string {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		return pgErr.Code
	}
	return ""
}

const (
	insufficientPrivilege = "42501"
	codeUniqueViolation   = "23505"
	checkViolation        = "23514"
)

func count(t *testing.T, ctx context.Context, q interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, sql string, args ...any) int {
	t.Helper()
	var n int
	require.NoError(t, q.QueryRow(ctx, sql, args...).Scan(&n))
	return n
}
