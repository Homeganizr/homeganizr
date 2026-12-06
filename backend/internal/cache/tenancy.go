package cache

import (
	"github.com/homeganizr/homeganizr/backend/internal/repository"
)

// The household and identity repositories are not cached: every method is a
// generated pass-through. Household reads happen inside a transaction whose
// writes a cache could not see, and the identity tables decide who is
// signed in, where a stale answer is a security fault.

// HouseholdRepository wraps a repository.HouseholdRepository.
type HouseholdRepository struct {
	next repository.HouseholdRepository
}

func NewHouseholdRepository(next repository.HouseholdRepository) *HouseholdRepository {
	return &HouseholdRepository{next: next}
}

// MemberRepository wraps a repository.MemberRepository.
type MemberRepository struct {
	next repository.MemberRepository
}

func NewMemberRepository(next repository.MemberRepository) *MemberRepository {
	return &MemberRepository{next: next}
}

// CredentialRepository wraps a repository.CredentialRepository.
type CredentialRepository struct {
	next repository.CredentialRepository
}

func NewCredentialRepository(next repository.CredentialRepository) *CredentialRepository {
	return &CredentialRepository{next: next}
}

// SessionRepository wraps a repository.SessionRepository.
type SessionRepository struct {
	next repository.SessionRepository
}

func NewSessionRepository(next repository.SessionRepository) *SessionRepository {
	return &SessionRepository{next: next}
}

// ThrottleRepository wraps a repository.ThrottleRepository.
type ThrottleRepository struct {
	next repository.ThrottleRepository
}

func NewThrottleRepository(next repository.ThrottleRepository) *ThrottleRepository {
	return &ThrottleRepository{next: next}
}

// RateLimitRepository wraps a repository.RateLimitRepository.
type RateLimitRepository struct {
	next repository.RateLimitRepository
}

func NewRateLimitRepository(next repository.RateLimitRepository) *RateLimitRepository {
	return &RateLimitRepository{next: next}
}
