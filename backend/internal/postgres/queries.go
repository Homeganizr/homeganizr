package postgres

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/homeganizr/homeganizr/backend/internal/postgres/gen"
	"github.com/homeganizr/homeganizr/backend/internal/repository"
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// householdQueries returns the queries of the household transaction ctx
// carries, and that transaction's household, which every household query
// names itself (row-level security then checks it again).
func householdQueries(ctx context.Context) (*gen.Queries, uuid.UUID, error) {
	tx, err := householdTx(ctx)
	if err != nil {
		return nil, uuid.Nil, err
	}
	// householdTx has checked that the tenant is the transaction's household.
	id, _ := tenant.From(ctx)
	return gen.New(tx), id, nil
}

// identityQueries returns the queries of the transaction ctx carries.
func identityQueries(ctx context.Context) (*gen.Queries, error) {
	tx, err := identityTx(ctx)
	if err != nil {
		return nil, err
	}
	return gen.New(tx), nil
}

// notFound maps "no row" to repository.ErrNotFound.
func notFound(err error) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return repository.ErrNotFound
	}
	return err
}

// uniqueViolation reports whether err breaks the unique constraint named.
func uniqueViolation(err error, constraint string) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == "23505" && pgErr.ConstraintName == constraint
}
