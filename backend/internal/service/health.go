// Package service holds business rules.
package service

import (
	"context"
	"fmt"

	"github.com/homeganizr/homeganizr/backend/internal/repository"
)

// HealthStatus is the result of a health check.
type HealthStatus struct {
	Status  string
	Version string
}

type HealthService struct {
	repo    repository.HealthRepository
	version string
}

func NewHealthService(repo repository.HealthRepository, version string) *HealthService {
	return &HealthService{repo: repo, version: version}
}

// Check reports ok when the database answers.
func (s *HealthService) Check(ctx context.Context) (HealthStatus, error) {
	if err := s.repo.Ping(ctx); err != nil {
		return HealthStatus{}, fmt.Errorf("database ping: %w", err)
	}
	return HealthStatus{Status: "ok", Version: s.version}, nil
}
