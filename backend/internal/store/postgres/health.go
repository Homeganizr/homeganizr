// Package postgres implements the repository interfaces on PostgreSQL.
package postgres

import (
	"context"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// HealthRepository pings the database through a sqlc query.
type HealthRepository struct {
	q *gen.Queries
}

func NewHealthRepository(pool *pgxpool.Pool) *HealthRepository {
	return &HealthRepository{q: gen.New(pool)}
}

func (r *HealthRepository) Ping(ctx context.Context) error {
	_, err := r.q.Ping(ctx)
	return err
}
