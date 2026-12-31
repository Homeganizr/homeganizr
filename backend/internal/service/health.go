// Package service holds business rules.
package service

import (
	"context"
	"fmt"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// HealthStatus is the result of a health check.
type HealthStatus struct {
	Status  string
	Version string
	// Demo is nil on a normal server.
	Demo *DemoState
}

type HealthService struct {
	repo    store.HealthRepository
	version string
	demo    *Demo
}

func NewHealthService(repo store.HealthRepository, version string) *HealthService {
	return &HealthService{repo: repo, version: version}
}

// WithDemo makes the health check say that the server is a demo; nil: it is not.
func (s *HealthService) WithDemo(d *Demo) *HealthService {
	s.demo = d
	return s
}

// Check reports ok when the database answers.
func (s *HealthService) Check(ctx context.Context) (HealthStatus, error) {
	if err := s.repo.Ping(ctx); err != nil {
		return HealthStatus{}, fmt.Errorf("database ping: %w", err)
	}
	st := HealthStatus{Status: "ok", Version: s.version}
	if s.demo != nil {
		demo, err := s.demo.State(ctx)
		if err != nil {
			return HealthStatus{}, fmt.Errorf("demo state: %w", err)
		}
		st.Demo = &demo
	}
	return st, nil
}
