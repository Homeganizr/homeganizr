package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
)

// ErrAlreadyInvited is returned when the household already has a waiting
// invite for the email.
var ErrAlreadyInvited = errors.New("the email already has a waiting invite in the household")

// Invite is a waiting invite of a household: a person the owner named, who
// joins by opening the emailed link and choosing a password. Its token is
// only ever in the email; the repository keeps its hash.
type Invite struct {
	ID          uuid.UUID
	HouseholdID uuid.UUID
	Name        string
	Email       string // normalised: trimmed, lower-cased
	CreatedAt   time.Time
	// SentAt is when the latest email was handed to delivery; ExpiresAt when
	// its link stops working.
	SentAt    time.Time
	ExpiresAt time.Time
	// DeliveryFailed: the mail server did not accept the last email of the
	// invite.
	DeliveryFailed bool
}

// NewInvite is an invite to store in the transaction's household.
type NewInvite struct {
	ID        uuid.UUID
	TokenHash []byte // the SHA-256 of the emailed token
	Name      string
	Email     string
	At        time.Time
	ExpiresAt time.Time
}

// Headcount is a household's people as the ceiling counts them: its
// members and its invites, expired ones included; and whether one address
// has an invite.
type Headcount struct {
	People  int
	Invited bool
}

// InviteRepository stores invites. Every method but FindByToken works in a
// household transaction, on the transaction's household only; FindByToken
// works in an identity transaction presenting the token's hash
// (lookup.WithInvite), and sees that one invite and nothing else.
type InviteRepository interface {
	// Create stores a waiting invite. It returns ErrAlreadyInvited when the
	// household has one for the email.
	Create(ctx context.Context, n NewInvite) (Invite, error)
	// List returns the household's invites, the oldest first, expired ones
	// included.
	List(ctx context.Context) ([]Invite, error)
	// Headcount counts the household's members and invites, and whether
	// email has an invite, in one snapshot: a join committing meanwhile (an
	// invite becoming a member) is counted whole or not at all.
	Headcount(ctx context.Context, email string) (Headcount, error)
	// Get returns the invite, or ErrNotFound for one of another household.
	Get(ctx context.Context, id uuid.UUID) (Invite, error)
	// Propose gives the invite a pending link beside the one in use, which
	// keeps working: the new token and its end take the place of the old
	// ones only when Promote says the mail server accepted the email. It
	// returns the invite as it stands now, with the link in use and its own
	// end; the new end shows once Promote has run. A pending link that was never
	// promoted is replaced. ErrNotFound for an invite of another household.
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
	// FailSend marks a first invite whose email was not accepted, and reports
	// whether the mark changed. Nothing happens unless the invite's link
	// still has this hash and no pending link is waiting.
	FailSend(ctx context.Context, id uuid.UUID, tokenHash []byte) (bool, error)
	// Delete removes the invite. ErrNotFound for an invite of another
	// household.
	Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error
	// Claim uses up a live invite in a redemption transaction. The database
	// verifies the decoded link proof and checks expiry after taking the row
	// lock. It returns ErrNotFound if the invite cannot be claimed.
	Claim(ctx context.Context, id uuid.UUID, proof []byte) error
	// FindByToken returns the invite whose token hash is presented
	// (identity transaction), expired or not, or ErrNotFound. The hash may
	// be that of the link in use or of the pending one; ExpiresAt is the end
	// of the link presented.
	FindByToken(ctx context.Context, tokenHash []byte) (Invite, error)
}
