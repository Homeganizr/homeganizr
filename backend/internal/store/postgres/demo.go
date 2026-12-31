package postgres

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// DemoRepository stores what makes a household a demo's.
type DemoRepository struct{}

func NewDemoRepository() *DemoRepository { return &DemoRepository{} }

func (r *DemoRepository) Lock(ctx context.Context) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.LockDemo(ctx)
}

func (r *DemoRepository) SeededAt(ctx context.Context) (time.Time, error) {
	q, err := queries(ctx)
	if err != nil {
		return time.Time{}, err
	}
	at, err := q.GetDemoSeededAt(ctx)
	if err != nil {
		return time.Time{}, notFound(err)
	}
	if at == nil {
		return time.Time{}, store.ErrNotDemo
	}
	return *at, nil
}

func (r *DemoRepository) CreateHousehold(ctx context.Context, timeZone string, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	err = q.CreateDemoHousehold(ctx, gen.CreateDemoHouseholdParams{TimeZone: timeZone, SeededAt: at})
	if uniqueViolation(err, householdKey) {
		return store.ErrHouseholdExists
	}
	return err
}

func (r *DemoRepository) Erase(ctx context.Context) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if err := q.AllowDemoResetTime(ctx); err != nil {
		return err
	}
	err = q.EraseDemoHousehold(ctx)
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		switch pgErr.Code {
		case "55000": // object_not_in_prerequisite_state, raised by the function
			return store.ErrNotDemo
		case "55P03", "40P01": // lock_not_available, deadlock_detected
			return store.ErrDemoBusy
		}
	}
	return err
}
