package postgres

import (
	"context"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The database enforces the rules on members, emails and sessions itself.
func TestTheSchemaHoldsTheMembersToTheirRules(t *testing.T) {
	d := newTestDB(t)
	sam := d.household(t, "sam@example.com")
	add := func(name, colour string, owner bool) (id uuid.UUID, err error) {
		id = newID()
		return id, d.in(t, func(ctx context.Context) error {
			_, err := NewMemberRepository().Create(ctx, store.NewMember{ID: id, Name: name, Colour: colour, Language: "en", Owner: owner, CreatedAt: at})
			return err
		})
	}
	credential := func(member uuid.UUID, email string) error {
		return d.in(t, func(ctx context.Context) error {
			return NewCredentialRepository().Create(ctx, store.Credential{MemberID: member, Email: email, PasswordHash: "$argon2id$x"}, at)
		})
	}

	_, err := add("Kim", "magenta", false)
	assert.Equal(t, codeUniqueViolation, pgCode(err), "a colour is one member's")
	_, err = add("Kim", "violet", true)
	assert.Equal(t, codeUniqueViolation, pgCode(err), "one owner")
	kim, err := add("Kim", "yellow", false)
	require.NoError(t, err)

	require.ErrorIs(t, credential(kim, "sam@example.com"), store.ErrEmailInUse)
	// What the server's own lower-casing makes passes, letters beyond A to Z
	// included, whatever the database's locale.
	require.NoError(t, credential(kim, strings.ToLower("ÉLODIE.Ünal@Example.COM")))

	device, _ := d.device(t, sam, "sam's browser")
	err = d.in(t, func(ctx context.Context) error {
		_, err := txOf(ctx).Exec(ctx, `INSERT INTO sessions (token_hash, member_id, device_id, created_at, last_used_at, expires_at)
			VALUES (sha256('token'), $1, $2, now(), now(), now() + interval '1 day')`, newID(), device)
		return err
	})
	assert.Equal(t, "23503", pgCode(err), "a session is of a member who exists")
}
