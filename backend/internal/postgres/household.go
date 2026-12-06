package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/postgres/gen"
	"github.com/homeganizr/homeganizr/backend/internal/repository"
)

// HouseholdRepository stores households. It takes its queries from the
// household transaction in the context (Transactor.Do).
type HouseholdRepository struct{}

func NewHouseholdRepository() *HouseholdRepository { return &HouseholdRepository{} }

func (r *HouseholdRepository) Create(ctx context.Context, timeZone string, createdAt time.Time) (repository.Household, error) {
	q, id, err := householdQueries(ctx)
	if err != nil {
		return repository.Household{}, err
	}
	if err := q.CreateHousehold(ctx, gen.CreateHouseholdParams{ID: id, TimeZone: timeZone, CreatedAt: createdAt}); err != nil {
		return repository.Household{}, err
	}
	return repository.Household{ID: id, TimeZone: timeZone, CreatedAt: createdAt}, nil
}

func (r *HouseholdRepository) Get(ctx context.Context) (repository.Household, error) {
	q, id, err := householdQueries(ctx)
	if err != nil {
		return repository.Household{}, err
	}
	h, err := q.GetHousehold(ctx, id)
	if err != nil {
		return repository.Household{}, notFound(err)
	}
	return repository.Household{ID: h.ID, TimeZone: h.TimeZone, CreatedAt: h.CreatedAt}, nil
}

// MemberRepository stores the members of the transaction's household.
type MemberRepository struct{}

func NewMemberRepository() *MemberRepository { return &MemberRepository{} }

func (r *MemberRepository) Create(ctx context.Context, m repository.NewMember) (repository.Member, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return repository.Member{}, err
	}
	err = q.CreateMember(ctx, gen.CreateMemberParams{
		ID: m.ID, HouseholdID: household, Name: m.Name, Colour: m.Colour,
		Language: m.Language, Owner: m.Owner, CreatedAt: m.CreatedAt,
	})
	if err != nil {
		return repository.Member{}, err
	}
	return repository.Member{
		ID: m.ID, HouseholdID: household, Name: m.Name, Colour: m.Colour, Language: m.Language,
		Owner: m.Owner, CreatedAt: m.CreatedAt, UpdatedAt: m.CreatedAt,
	}, nil
}

func (r *MemberRepository) Get(ctx context.Context, id uuid.UUID) (repository.Member, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return repository.Member{}, err
	}
	m, err := q.GetMember(ctx, gen.GetMemberParams{HouseholdID: household, ID: id})
	if err != nil {
		return repository.Member{}, notFound(err)
	}
	return memberFromRow(m), nil
}

func (r *MemberRepository) UpdateLanguage(ctx context.Context, id uuid.UUID, language string, at time.Time) (repository.Member, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return repository.Member{}, err
	}
	m, err := q.UpdateMemberLanguage(ctx, gen.UpdateMemberLanguageParams{HouseholdID: household, ID: id, Language: language, UpdatedAt: at})
	if err != nil {
		return repository.Member{}, notFound(err)
	}
	return memberFromRow(m), nil
}

func memberFromRow(m gen.Member) repository.Member {
	return repository.Member{
		ID: m.ID, HouseholdID: m.HouseholdID, Name: m.Name, Colour: m.Colour, Language: m.Language,
		Owner: m.Owner, CreatedAt: m.CreatedAt, UpdatedAt: m.UpdatedAt,
	}
}
