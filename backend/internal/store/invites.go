package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
)

// ErrAlreadyInvited is returned when there is already a waiting invite for the
// email.
var ErrAlreadyInvited = errors.New("the email already has a waiting invite")

// Invite is a waiting invite: a person the owner named, who
// joins by opening the emailed link and choosing a password. Its token is
// only ever in the email; the repository keeps its hash.
type Invite struct {
	ID        uuid.UUID
	Name      string
	Email     string // normalised: trimmed, lower-cased
	CreatedAt time.Time
	// SentAt is when the latest email was handed to delivery; ExpiresAt when
	// its link stops working.
	SentAt    time.Time
	ExpiresAt time.Time
	// DeliveryFailed: the mail server did not accept the last email that sent
	// the invite again. A first invite's email never sets it.
	DeliveryFailed bool
}

// NewInvite is an invite to store.
type NewInvite struct {
	ID        uuid.UUID
	TokenHash []byte // the SHA-256 of the emailed token
	Name      string
	Email     string
	At        time.Time
	ExpiresAt time.Time
}

// Headcount is the household's people as the ceiling counts them: its
// members and its invites, expired ones included; and whether one address
// has an invite.
type Headcount struct {
	People  int
	Invited bool
}

// InviteRepository stores invites. A withdrawn invite is never returned nor
// changed: every method answers as if there were none.
type InviteRepository interface {
	// Create stores a waiting invite. It returns ErrAlreadyInvited when the
	// email has one.
	Create(ctx context.Context, n NewInvite) (Invite, error)
	// List returns the invites, the oldest first, expired ones included.
	List(ctx context.Context) ([]Invite, error)
	// Headcount counts the household's members and invites, and whether
	// email has an invite, in one snapshot: a join committing meanwhile (an
	// invite becoming a member) is counted whole or not at all.
	Headcount(ctx context.Context, email string) (Headcount, error)
	// Get returns the invite, or ErrNotFound.
	Get(ctx context.Context, id uuid.UUID) (Invite, error)
	// Propose gives the invite a pending link beside the one in use, which
	// keeps working: the new token and its end take the place of the old
	// ones only when Promote says the mail server accepted the email. It
	// returns the invite as it stands now, with the link in use and its own
	// end; the new end shows once Promote has run. A pending link that was never
	// promoted is replaced.
	Propose(ctx context.Context, id uuid.UUID, tokenHash []byte, at, expiresAt time.Time) (Invite, error)
	// Promote makes the pending link with this hash the invite's link: the
	// one in use stops working, and the invite is no longer marked as not
	// delivered. It reports false, and changes nothing, when
	// that link is no longer the pending one (another Propose replaced it,
	// the invite was used up or withdrawn).
	Promote(ctx context.Context, id uuid.UUID, tokenHash []byte) (bool, error)
	// FailResend forgets the pending link with this hash, whose email was not
	// accepted, and marks the invite as not delivered, in one statement. The
	// link in use is not touched. It reports whether the mark changed.
	// Nothing happens when that link is no longer the pending one.
	FailResend(ctx context.Context, id uuid.UUID, tokenHash []byte) (bool, error)
	// Delete withdraws the invite. ErrNotFound also when the actor is not the
	// owner.
	Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error
	// Use deletes the invite whose link in use, or pending one, has this
	// hash, and returns when that link runs out, or ErrNotFound. The
	// caller refuses, and rolls back, when it has run out.
	Use(ctx context.Context, id uuid.UUID, tokenHash []byte) (expiresAt time.Time, err error)
	// FindByToken returns the invite the link with this hash belongs to,
	// expired or not, or ErrNotFound. The link may be the one in use or the
	// pending one; ExpiresAt is the end of the link presented.
	FindByToken(ctx context.Context, tokenHash []byte) (Invite, error)
}
