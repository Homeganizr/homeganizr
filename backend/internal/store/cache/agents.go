package cache

import (
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// AgentTokenRepository wraps a store.AgentTokenRepository. Not cached, like
// the other household and identity repositories (see tenancy.go): a revoked
// token must stop working at once, on every instance, so every method is a
// generated pass-through.
type AgentTokenRepository struct {
	next store.AgentTokenRepository
}

func NewAgentTokenRepository(next store.AgentTokenRepository) *AgentTokenRepository {
	return &AgentTokenRepository{next: next}
}
