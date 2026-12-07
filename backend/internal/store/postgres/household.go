package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// HouseholdRepository stores households. It takes its queries from the
// household transaction in the context (Transactor.Do).
type HouseholdRepository struct {
	// lockWait is how long LockRollForward waits for the household's lock.
	lockWait time.Duration
}

func NewHouseholdRepository() *HouseholdRepository {
	return &HouseholdRepository{lockWait: rollForwardLockWait}
}

func (r *HouseholdRepository) Create(ctx context.Context, timeZone string, createdAt time.Time) (store.Household, error) {
	q, id, err := householdQueries(ctx)
	if err != nil {
		return store.Household{}, err
	}
	if err := q.CreateHousehold(ctx, gen.CreateHouseholdParams{ID: id, TimeZone: timeZone, CreatedAt: createdAt}); err != nil {
		return store.Household{}, err
	}
	return store.Household{ID: id, TimeZone: timeZone, CreatedAt: createdAt}, nil
}

func (r *HouseholdRepository) Get(ctx context.Context) (store.Household, error) {
	q, id, err := householdQueries(ctx)
	if err != nil {
		return store.Household{}, err
	}
	h, err := q.GetHousehold(ctx, id)
	if err != nil {
		return store.Household{}, notFound(err)
	}
	return store.Household{ID: h.ID, TimeZone: h.TimeZone, CreatedAt: h.CreatedAt}, nil
}

func (r *HouseholdRepository) SetRollForwardAt(ctx context.Context, at time.Time) error {
	q, id, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	return q.SetRollForwardAt(ctx, gen.SetRollForwardAtParams{ID: id, At: at})
}

// rollForwardLockWait is how long a caller waits for another to finish
// bringing the household's tasks up to date, as tasksLockWait.
const rollForwardLockWait = 2 * time.Second

func (r *HouseholdRepository) LockRollForward(ctx context.Context) error {
	q, id, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	return boundedLock(ctx, q, r.lockWait, store.ErrTasksBusy, func() error { return q.LockRollForward(ctx, id.String()) })
}

// RollForwardRepository finds the households whose tasks are due to be
// brought up to date. It takes its queries from the identity transaction in
// the context (IdentityTransactor.Do): it names no household, and asks the
// owner's function, which answers with ids only.
type RollForwardRepository struct{}

func NewRollForwardRepository() *RollForwardRepository { return &RollForwardRepository{} }

func (r *RollForwardRepository) Due(ctx context.Context) ([]uuid.UUID, error) {
	q, err := identityQueries(ctx)
	if err != nil {
		return nil, err
	}
	return q.HouseholdsToRollForward(ctx)
}

// MemberRepository stores the members of the transaction's household.
type MemberRepository struct{}

func NewMemberRepository() *MemberRepository { return &MemberRepository{} }

func (r *MemberRepository) Create(ctx context.Context, m store.NewMember) (store.Member, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Member{}, err
	}
	err = q.CreateMember(ctx, gen.CreateMemberParams{
		ID: m.ID, HouseholdID: household, Name: m.Name, Colour: m.Colour,
		Language: m.Language, Owner: m.Owner, CreatedAt: m.CreatedAt,
	})
	if err != nil {
		return store.Member{}, err
	}
	return store.Member{
		ID: m.ID, HouseholdID: household, Name: m.Name, Colour: m.Colour, Language: m.Language,
		Owner: m.Owner, CreatedAt: m.CreatedAt, UpdatedAt: m.CreatedAt,
	}, nil
}

func (r *MemberRepository) Get(ctx context.Context, id uuid.UUID) (store.Member, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Member{}, err
	}
	m, err := q.GetMember(ctx, gen.GetMemberParams{HouseholdID: household, ID: id})
	if err != nil {
		return store.Member{}, notFound(err)
	}
	return memberFromRow(m), nil
}

func (r *MemberRepository) List(ctx context.Context) ([]store.Member, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListMembers(ctx, household)
	if err != nil {
		return nil, err
	}
	members := make([]store.Member, len(rows))
	for i, m := range rows {
		members[i] = memberFromRow(gen.Member(m))
	}
	return members, nil
}

func (r *MemberRepository) UpdateLanguage(ctx context.Context, id uuid.UUID, language string, at time.Time) (store.Member, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Member{}, err
	}
	m, err := q.UpdateMemberLanguage(ctx, gen.UpdateMemberLanguageParams{HouseholdID: household, ID: id, Language: language, UpdatedAt: at})
	if err != nil {
		return store.Member{}, notFound(err)
	}
	return memberFromRow(m), nil
}

func memberFromRow(m gen.Member) store.Member {
	return store.Member{
		ID: m.ID, HouseholdID: m.HouseholdID, Name: m.Name, Colour: m.Colour, Language: m.Language,
		Owner: m.Owner, CreatedAt: m.CreatedAt, UpdatedAt: m.UpdatedAt,
	}
}
