// Package auth is what identifying a request produces, and nothing about how
// the proof arrived. One step, the authenticator, turns the proof a carrier
// read (the session cookie today; a header for apps and access tokens later)
// into an Identity, "this member of this household", and places it in the
// context with the tenant. Nothing below that step knows or asks which
// carrier brought the proof.
package auth

import (
	"context"
	"errors"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// Kind is the kind of proof a carrier read.
type Kind int

const (
	// KindSession is the opaque value of a session: a signed-in device.
	KindSession Kind = iota + 1
)

// Proof is what a carrier read from a request. Its value is a secret: it is
// never logged.
type Proof struct {
	Kind  Kind
	Value string
}

// ErrNotSignedIn means the proof identifies nobody: unknown, malformed,
// ended or expired.
var ErrNotSignedIn = errors.New("not signed in")

// Identity is the member a request acts as.
type Identity struct {
	MemberID    uuid.UUID
	HouseholdID uuid.UUID
	// Language is the member's saved language, which wins over the request's
	// Accept-Language.
	Language string
	// TimeFormat is the time format the member chose ("h12" or "h24"), or
	// "" while they have chosen none.
	TimeFormat string
	// SessionKey identifies the session the request was proven with (the
	// hash of its value, never the value), so that signing out ends that
	// session alone. It is nil for a proof that is not a session.
	SessionKey []byte
}

type identityKey struct{}

// With returns ctx acting as id: the identity, and the tenant context of its
// household.
func With(ctx context.Context, id Identity) context.Context {
	return context.WithValue(tenant.With(ctx, id.HouseholdID), identityKey{}, id)
}

// From returns the identity ctx carries, and false when the request is not
// signed in.
func From(ctx context.Context) (Identity, bool) {
	id, ok := ctx.Value(identityKey{}).(Identity)
	return id, ok
}
