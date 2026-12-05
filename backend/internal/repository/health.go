// Package repository holds the storage interfaces the services depend on.
package repository

import "context"

// HealthRepository checks that storage is reachable.
type HealthRepository interface {
	Ping(ctx context.Context) error
}
