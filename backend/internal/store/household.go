package store

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// Household data. These repositories work only inside the transactor's
// household transaction: they act on the transaction's household, take no
// household id from their caller, and fail outside one.

// Household is a household. It has no name of its own.
type Household struct {
	ID        uuid.UUID
	TimeZone  string // an IANA time zone name
	CreatedAt time.Time
}

// HouseholdRepository stores households.
type HouseholdRepository interface {
	// Create stores the transaction's household, with its id.
	Create(ctx context.Context, timeZone string, createdAt time.Time) (Household, error)
	// Get returns the transaction's household.
	Get(ctx context.Context) (Household, error)
}

// Member is a person of a household.
type Member struct {
	ID          uuid.UUID
	HouseholdID uuid.UUID
	Name        string
	Colour      string // a MemberColour of the API contract
	Language    string // a Language of the API contract
	Owner       bool
	CreatedAt   time.Time
	UpdatedAt   time.Time
}

// NewMember is a member to create in the transaction's household.
type NewMember struct {
	ID        uuid.UUID
	Name      string
	Colour    string
	Language  string
	Owner     bool
	CreatedAt time.Time
}

// MemberRepository stores the members of the transaction's household.
type MemberRepository interface {
	Create(ctx context.Context, m NewMember) (Member, error)
	// Get returns ErrNotFound for a member of another household.
	Get(ctx context.Context, id uuid.UUID) (Member, error)
	// List returns the household's members, the oldest first.
	List(ctx context.Context) ([]Member, error)
	UpdateLanguage(ctx context.Context, id uuid.UUID, language string, at time.Time) (Member, error)
}
