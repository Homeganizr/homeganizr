// Package lookup carries what a request presents before any household is
// known: the email a sign-in or a creation was given, and the hash of the
// session token a request carries. The identity transactor turns them into
// transaction-local settings, and the row-level security of the identity
// tables shows a transaction exactly the credential of that email and the
// session of that hash, and nothing else. Like the tenant context, it is set
// by the service that knows the value and read by the transactor alone.
package lookup

import "context"

// Presented is what an identity transaction may look up.
type Presented struct {
	// Email is a normalised email (service.NormalizeEmail).
	Email string
	// SessionHash is the SHA-256 of a session token.
	SessionHash []byte
}

type presentedKey struct{}

// WithEmail returns ctx presenting email, keeping a session hash already
// presented.
func WithEmail(ctx context.Context, email string) context.Context {
	p := From(ctx)
	p.Email = email
	return context.WithValue(ctx, presentedKey{}, p)
}

// WithSession returns ctx presenting the session token hash, keeping an
// email already presented.
func WithSession(ctx context.Context, tokenHash []byte) context.Context {
	p := From(ctx)
	p.SessionHash = tokenHash
	return context.WithValue(ctx, presentedKey{}, p)
}

// From returns what ctx presents; the zero value when nothing.
func From(ctx context.Context) Presented {
	p, _ := ctx.Value(presentedKey{}).(Presented)
	return p
}
