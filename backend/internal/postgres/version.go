package postgres

import (
	"context"
	"fmt"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/homeganizr/homeganizr/backend/internal/pgversion"
)

// CheckServerVersion refuses a server older than PostgreSQL 15
// (pgversion.ErrTooOld). serve calls it at start-up; migrate checks the same
// before migrating.
func CheckServerVersion(ctx context.Context, pool *pgxpool.Pool) error {
	var v string
	if err := pool.QueryRow(ctx, pgversion.Query).Scan(&v); err != nil {
		return fmt.Errorf("read the server version: %w", err)
	}
	return pgversion.Check(v)
}
