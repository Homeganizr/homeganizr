// Package cache wraps repositories with caching. Wrappers are generated
// pass-throughs (tools/repogen) until a method gets a hand-written cache.
package cache

import (
	"github.com/homeganizr/homeganizr/backend/internal/repository"
)

// HealthRepository caches a repository.HealthRepository. Methods that are not
// written by hand are generated pass-throughs.
type HealthRepository struct {
	next repository.HealthRepository
}

func NewHealthRepository(next repository.HealthRepository) *HealthRepository {
	return &HealthRepository{next: next}
}
