package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// CredentialRepository stores credentials.
type CredentialRepository struct{}

func NewCredentialRepository() *CredentialRepository { return &CredentialRepository{} }

// credentialsEmailKey is the unique constraint on email.
const credentialsEmailKey = "credentials_email_key"

func (r *CredentialRepository) Create(ctx context.Context, c store.Credential, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	err = q.CreateCredential(ctx, gen.CreateCredentialParams{
		MemberID: c.MemberID, Email: c.Email, PasswordHash: &c.PasswordHash, CreatedAt: at,
	})
	if uniqueViolation(err, credentialsEmailKey) {
		return store.ErrEmailInUse
	}
	return err
}

func (r *CredentialRepository) FindByEmail(ctx context.Context, email string) (store.Credential, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Credential{}, err
	}
	c, err := q.GetCredentialByEmail(ctx, email)
	return store.Credential(c), notFound(err)
}

func (r *CredentialRepository) GetByMember(ctx context.Context, memberID uuid.UUID) (store.Credential, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Credential{}, err
	}
	c, err := q.GetCredentialByMember(ctx, memberID)
	return store.Credential(c), notFound(err)
}

func (r *CredentialRepository) HoldVerifier(ctx context.Context, memberID uuid.UUID, passwordHash string) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	_, err = q.HoldCredentialVerifier(ctx, gen.HoldCredentialVerifierParams{MemberID: memberID, PasswordHash: passwordHash})
	return notFound(err)
}

func (r *CredentialRepository) SetPassword(ctx context.Context, memberID uuid.UUID, passwordHash string, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.SetPassword(ctx, gen.SetPasswordParams{MemberID: memberID, PasswordHash: passwordHash, At: at}))
}

func (r *CredentialRepository) SetEmail(ctx context.Context, memberID uuid.UUID, email string, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	n, err := q.SetEmail(ctx, gen.SetEmailParams{MemberID: memberID, Email: email, At: at})
	if uniqueViolation(err, credentialsEmailKey) {
		return store.ErrEmailInUse
	}
	return changedOne(n, err)
}
