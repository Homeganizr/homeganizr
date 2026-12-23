package postgres

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// invitesHouseholdEmailKey is the unique constraint on a household's invite
// addresses (00008_invites.sql).
const invitesHouseholdEmailKey = "invites_household_email_key"

// InviteRepository stores invites. Its household methods take their queries
// from the household transaction in the context (Transactor.Do); FindByToken
// from the identity transaction (IdentityTransactor.Do).
type InviteRepository struct{}

func NewInviteRepository() *InviteRepository { return &InviteRepository{} }

func (r *InviteRepository) Create(ctx context.Context, n store.NewInvite) (store.Invite, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Invite{}, err
	}
	row, err := q.CreateInvite(ctx, gen.CreateInviteParams{
		ID: n.ID, HouseholdID: household, TokenHash: n.TokenHash, Email: n.Email, Name: n.Name, At: n.At, ExpiresAt: n.ExpiresAt,
	})
	if uniqueViolation(err, invitesHouseholdEmailKey) {
		return store.Invite{}, store.ErrAlreadyInvited
	}
	if err != nil {
		return store.Invite{}, err
	}
	return inviteFromRow(gen.ListInvitesRow(row)), nil
}

func (r *InviteRepository) List(ctx context.Context) ([]store.Invite, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListInvites(ctx, household)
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
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Headcount{}, err
	}
	row, err := q.CountHouseholdPeople(ctx, gen.CountHouseholdPeopleParams{HouseholdID: household, Email: email})
	if err != nil {
		return store.Headcount{}, err
	}
	return store.Headcount{People: int(row.People), Invited: row.Invited}, nil
}

func (r *InviteRepository) Get(ctx context.Context, id uuid.UUID) (store.Invite, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Invite{}, err
	}
	row, err := q.GetInvite(ctx, gen.GetInviteParams{HouseholdID: household, ID: id})
	if err != nil {
		return store.Invite{}, notFound(err)
	}
	return inviteFromRow(gen.ListInvitesRow(row)), nil
}

func (r *InviteRepository) Propose(ctx context.Context, id uuid.UUID, tokenHash []byte, at, expiresAt time.Time) (store.Invite, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Invite{}, err
	}
	row, err := q.ProposeInvitePending(ctx, gen.ProposeInvitePendingParams{TokenHash: tokenHash, At: &at, ExpiresAt: &expiresAt, HouseholdID: household, ID: id})
	if err != nil {
		return store.Invite{}, notFound(err)
	}
	return inviteFromRow(gen.ListInvitesRow(row)), nil
}

func (r *InviteRepository) Promote(ctx context.Context, id uuid.UUID, tokenHash []byte) (bool, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return false, err
	}
	return q.PromoteInvitePending(ctx, gen.PromoteInvitePendingParams{HouseholdID: household, ID: id, TokenHash: tokenHash})
}

func (r *InviteRepository) FailResend(ctx context.Context, id uuid.UUID, tokenHash []byte) (bool, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return false, err
	}
	marked, err := q.FailInviteResend(ctx, gen.FailInviteResendParams{HouseholdID: household, ID: id, TokenHash: tokenHash})
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return marked, err
}

func (r *InviteRepository) FailSend(ctx context.Context, id uuid.UUID, tokenHash []byte) (bool, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return false, err
	}
	rows, err := q.FailInviteSend(ctx, gen.FailInviteSendParams{HouseholdID: household, ID: id, TokenHash: tokenHash})
	return rows > 0, err
}

func (r *InviteRepository) Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	removed, err := q.DeleteInvite(ctx, gen.DeleteInviteParams{HouseholdID: household, ID: id, Actor: actor, At: at})
	if err != nil {
		return err
	}
	if !removed {
		return store.ErrNotFound
	}
	return nil
}

func (r *InviteRepository) Claim(ctx context.Context, id uuid.UUID, proof []byte) error {
	tx, err := householdTx(ctx)
	if err != nil {
		return err
	}
	scope, _ := ctx.Value(txKey{}).(*txScope)
	if !scope.inviteRedemption {
		return ErrNotInviteRedemption
	}
	household, _ := tenant.From(ctx)
	q := gen.New(inviteProofQuery{Tx: tx})
	claimed, err := q.ClaimInvite(ctx, gen.ClaimInviteParams{HouseholdID: household, ID: id, Proof: proof})
	if err != nil {
		return err
	}
	if !claimed {
		return store.ErrNotFound
	}
	return nil
}

// Keep the proof in a bind parameter even when the pool defaults to simple
// protocol. PostgreSQL's bind logging is controlled by the database operator.
type inviteProofQuery struct{ pgx.Tx }

func (q inviteProofQuery) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	return q.Tx.QueryRow(ctx, sql, append([]any{pgx.QueryExecModeExec}, args...)...)
}

func (r *InviteRepository) FindByToken(ctx context.Context, tokenHash []byte) (store.Invite, error) {
	q, err := identityQueries(ctx)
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
		ID: row.ID, HouseholdID: row.HouseholdID, Name: row.Name, Email: row.Email,
		CreatedAt: row.CreatedAt, SentAt: row.SentAt, ExpiresAt: row.ExpiresAt, DeliveryFailed: row.DeliveryFailed,
	}
}
