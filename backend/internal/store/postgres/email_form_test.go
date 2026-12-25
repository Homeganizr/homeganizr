package postgres

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/assert"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// A writer that skips the stored form (service.StoredEmail) is refused by the
// database: an email that is not lower-cased, trimmed and in NFC, or whose
// domain has a punycode label, breaks a check, through the repositories and the
// application role.
func TestTheDatabaseRefusesAnEmailOutOfItsStoredForm(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	kim := d.addMember(t, "Kim", "lime")
	constraint := func(err error) string {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23514" {
			return pgErr.ConstraintName
		}
		return ""
	}
	for _, email := range []string{"kim\u0301@example.com", "kim@xn--bcher-kva.de", "kim@mail.xn--bcher-kva.de", "Kim@example.com", " kim@example.com"} {
		err := d.in(t, func(ctx context.Context) error {
			return NewCredentialRepository().Create(ctx, store.Credential{MemberID: kim, Email: email, PasswordHash: "$argon2id$x"}, at)
		})
		assert.Equal(t, "credentials_email_form", constraint(err), "%q", email)
		err = d.in(t, func(ctx context.Context) error {
			_, err := NewInviteRepository().Create(ctx, store.NewInvite{
				ID: newID(), TokenHash: inviteHash(email), Name: "Kim", Email: email, At: at, ExpiresAt: at.Add(time.Hour),
			})
			return err
		})
		assert.Equal(t, "invites_email_form", constraint(err), "%q", email)
	}
	// The stored form itself is accepted.
	assert.NoError(t, d.in(t, func(ctx context.Context) error {
		return NewCredentialRepository().Create(ctx, store.Credential{MemberID: kim, Email: "kim@bücher.de", PasswordHash: "$argon2id$x"}, at)
	}))
}
