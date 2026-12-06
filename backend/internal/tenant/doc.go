// Package tenant carries the household a request acts for: the tenant
// context. It is set once, at the edge, by the step that identifies the
// request (or by a service for the household it is creating), and read by
// the transactor, which scopes every household query to it.
package tenant

import (
	"context"

	"github.com/google/uuid"
)

type householdKey struct{}

// With returns ctx acting for the household id. The nil id is no household:
// From reports it as absent.
func With(ctx context.Context, householdID uuid.UUID) context.Context {
	return context.WithValue(ctx, householdKey{}, householdID)
}

// From returns the household ctx acts for, and false when it acts for none.
func From(ctx context.Context) (uuid.UUID, bool) {
	id, ok := ctx.Value(householdKey{}).(uuid.UUID)
	if !ok || id == uuid.Nil {
		return uuid.Nil, false
	}
	return id, true
}
