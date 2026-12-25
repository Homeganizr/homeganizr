package postgres

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// invitesEmailKey is the unique index on the addresses of the invites.
const invitesEmailKey = "invites_email_key"

// InviteRepository stores invites.
type InviteRepository struct{}

func NewInviteRepository() *InviteRepository { return &InviteRepository{} }

func (r *InviteRepository) Create(ctx context.Context, n store.NewInvite) (store.Invite, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Invite{}, err
	}
	row, err := q.CreateInvite(ctx, gen.CreateInviteParams{
		ID: n.ID, TokenHash: n.TokenHash, Email: n.Email, Name: n.Name, At: n.At, ExpiresAt: n.ExpiresAt,
	})
	if uniqueViolation(err, invitesEmailKey) {
		return store.Invite{}, store.ErrAlreadyInvited
	}
	if err != nil {
		return store.Invite{}, err
	}
	return inviteFromRow(gen.ListInvitesRow(row)), nil
}

func (r *InviteRepository) List(ctx context.Context) ([]store.Invite, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListInvites(ctx)
	if err != nil {
		return nil, err
	}
	invites := make([]store.Invite, len(rows))
	for i, row := range rows {
		invites[i] = inviteFromRow(row)
	}
	return invites, nil
}

func (r *InviteRepository) Headcount(ctx context.Context, email string) (store.Headcount, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Headcount{}, err
	}
	row, err := q.CountHouseholdPeople(ctx, email)
	if err != nil {
		return store.Headcount{}, err
	}
	return store.Headcount{People: int(row.People), Invited: row.Invited}, nil
}

func (r *InviteRepository) Get(ctx context.Context, id uuid.UUID) (store.Invite, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Invite{}, err
	}
	row, err := q.GetInvite(ctx, id)
	if err != nil {
		return store.Invite{}, notFound(err)
	}
	return inviteFromRow(gen.ListInvitesRow(row)), nil
}

func (r *InviteRepository) Propose(ctx context.Context, id uuid.UUID, tokenHash []byte, at, expiresAt time.Time) (store.Invite, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Invite{}, err
	}
	row, err := q.ProposeInvitePending(ctx, gen.ProposeInvitePendingParams{TokenHash: tokenHash, At: &at, ExpiresAt: &expiresAt, ID: id})
	if err != nil {
		return store.Invite{}, notFound(err)
	}
	return inviteFromRow(gen.ListInvitesRow(row)), nil
}

func (r *InviteRepository) Promote(ctx context.Context, id uuid.UUID, tokenHash []byte) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	n, err := q.PromoteInvitePending(ctx, gen.PromoteInvitePendingParams{ID: id, TokenHash: tokenHash})
	return n > 0, err
}

func (r *InviteRepository) FailResend(ctx context.Context, id uuid.UUID, tokenHash []byte) (bool, error) {
	q, err := queries(ctx)
	if err != nil {
		return false, err
	}
	marked, err := q.FailInviteResend(ctx, gen.FailInviteResendParams{ID: id, TokenHash: tokenHash})
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return marked, err
}

func (r *InviteRepository) Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if _, err := q.HoldOwner(ctx, actor); err != nil {
		return notFound(err)
	}
	return changedOne(q.WithdrawInvite(ctx, gen.WithdrawInviteParams{ID: id, Actor: actor, At: at}))
}

func (r *InviteRepository) Use(ctx context.Context, id uuid.UUID, tokenHash []byte) (time.Time, error) {
	q, err := queries(ctx)
	if err != nil {
		return time.Time{}, err
	}
	expires, err := q.UseInvite(ctx, gen.UseInviteParams{ID: id, TokenHash: tokenHash})
	return expires, notFound(err)
}

func (r *InviteRepository) FindByToken(ctx context.Context, tokenHash []byte) (store.Invite, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Invite{}, err
	}
	row, err := q.FindInviteByToken(ctx, tokenHash)
	if err != nil {
		return store.Invite{}, notFound(err)
	}
	return inviteFromRow(gen.ListInvitesRow(row)), nil
}

func inviteFromRow(row gen.ListInvitesRow) store.Invite {
	return store.Invite{
		ID: row.ID, Name: row.Name, Email: row.Email,
		CreatedAt: row.CreatedAt, SentAt: row.SentAt, ExpiresAt: row.ExpiresAt, DeliveryFailed: row.DeliveryFailed,
	}
}
