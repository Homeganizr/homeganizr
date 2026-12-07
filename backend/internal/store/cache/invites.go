package cache

import (
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// InviteRepository wraps a store.InviteRepository. Not cached, like the
// other household and identity repositories (see tenancy.go): every method
// is a generated pass-through.
type InviteRepository struct {
	next store.InviteRepository
}

func NewInviteRepository(next store.InviteRepository) *InviteRepository {
	return &InviteRepository{next: next}
}
