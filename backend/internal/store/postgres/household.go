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
type HouseholdRepository struct{}

func NewHouseholdRepository() *HouseholdRepository { return &HouseholdRepository{} }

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
