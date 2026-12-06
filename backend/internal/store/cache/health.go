// Package cache wraps repositories with caching. Wrappers are generated
// pass-throughs (tools/repogen) until a method gets a hand-written cache.
package cache

import (
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// HealthRepository caches a store.HealthRepository. Methods that are not
// written by hand are generated pass-throughs.
type HealthRepository struct {
	next store.HealthRepository
}

func NewHealthRepository(next store.HealthRepository) *HealthRepository {
	return &HealthRepository{next: next}
}
