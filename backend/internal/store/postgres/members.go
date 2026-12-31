package postgres

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// membersLockWait is how long a change that adds a person to the household
// (an invite, a join) waits for its turn, as for the places and tasks locks.
const membersLockWait = 2 * time.Second

// MemberRepository stores the members.
type MemberRepository struct{}

func NewMemberRepository() *MemberRepository { return &MemberRepository{} }

func (r *MemberRepository) Lock(ctx context.Context) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return boundedLock(ctx, q, membersLockWait, store.ErrMembersBusy, func() error { return q.LockMembers(ctx) })
}

func (r *MemberRepository) Create(ctx context.Context, m store.NewMember) (store.Member, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Member{}, err
	}
	if err := q.CreateMember(ctx, gen.CreateMemberParams(m)); err != nil {
		return store.Member{}, err
	}
	return store.Member{
		ID: m.ID, Name: m.Name, Colour: m.Colour, Language: m.Language,
		Owner: m.Owner, CreatedAt: m.CreatedAt, UpdatedAt: m.CreatedAt, Version: 1,
	}, nil
}

func (r *MemberRepository) Get(ctx context.Context, id uuid.UUID) (store.Member, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Member{}, err
	}
	m, err := q.GetMember(ctx, id)
	if err != nil {
		return store.Member{}, notFound(err)
	}
	return memberFromRow(m), nil
}

func (r *MemberRepository) GetWithHousehold(ctx context.Context, id uuid.UUID) (store.Member, store.Household, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Member{}, store.Household{}, err
	}
	row, err := q.GetMemberWithHousehold(ctx, id)
	if err != nil {
		return store.Member{}, store.Household{}, notFound(err)
	}
	m := memberFromRow(gen.GetMemberRow{
		ID: row.ID, Name: row.Name, Colour: row.Colour, Language: row.Language,
		Owner: row.Owner, CreatedAt: row.CreatedAt, UpdatedAt: row.UpdatedAt, TimeFormat: row.TimeFormat, Version: row.Version,
	})
	return m, store.Household{TimeZone: row.TimeZone, CreatedAt: row.HouseholdCreatedAt}, nil
}

func (r *MemberRepository) List(ctx context.Context) ([]store.Member, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListMembers(ctx)
	if err != nil {
		return nil, err
	}
	members := make([]store.Member, len(rows))
	for i, m := range rows {
		members[i] = memberFromRow(gen.GetMemberRow(m))
	}
	return members, nil
}

func (r *MemberRepository) UpdatePreferences(ctx context.Context, id uuid.UUID, p store.MemberPreferences, at time.Time) (store.Member, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Member{}, err
	}
	m, err := q.UpdateMemberPreferences(ctx, gen.UpdateMemberPreferencesParams{
		ID: id, Language: optionalText(p.Language), TimeFormat: optionalText(p.TimeFormat), UpdatedAt: at,
	})
	if err != nil {
		return store.Member{}, notFound(err)
	}
	return memberFromRow(gen.GetMemberRow(m)), nil
}

// membersColourKey is the unique index on the members' colours.
const membersColourKey = "members_colour_key"

func (r *MemberRepository) UpdateProfile(ctx context.Context, id uuid.UUID, p store.MemberProfile, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	n, err := q.UpdateMemberProfile(ctx, gen.UpdateMemberProfileParams{
		ID: id, Name: optionalText(p.Name), Colour: optionalText(p.Colour), UpdatedAt: at,
	})
	if uniqueViolation(err, membersColourKey) {
		return store.ErrColourTaken
	}
	return changedOne(n, err)
}

func (r *MemberRepository) Advance(ctx context.Context, id uuid.UUID, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return changedOne(q.AdvanceMember(ctx, gen.AdvanceMemberParams{ID: id, UpdatedAt: at}))
}

func (r *MemberRepository) Hold(ctx context.Context, id uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	_, err = q.HoldMember(ctx, id)
	return notFound(err)
}

func (r *MemberRepository) HoldExclusive(ctx context.Context, id uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	_, err = q.HoldMemberExclusive(ctx, id)
	return notFound(err)
}

func (r *MemberRepository) HandOver(ctx context.Context, from, to uuid.UUID, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if _, err := q.LockOwnerToChange(ctx, from); err != nil {
		return notFound(err)
	}
	// Anyone but the owner.
	if _, err := q.LockMemberToRemove(ctx, to); err != nil {
		return notFound(err)
	}
	// One owner at most, also between the two statements (members_one_owner_key).
	if err := changedOne(q.SetMemberOwner(ctx, gen.SetMemberOwnerParams{ID: from, Owner: false, UpdatedAt: at})); err != nil {
		return err
	}
	return changedOne(q.SetMemberOwner(ctx, gen.SetMemberOwnerParams{ID: to, Owner: true, UpdatedAt: at}))
}

func (r *MemberRepository) HoldOwner(ctx context.Context, id uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	_, err = q.HoldOwner(ctx, id)
	return notFound(err)
}

func (r *MemberRepository) HoldToRemove(ctx context.Context, id uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return holdToRemove(ctx, q, id)
}

func holdToRemove(ctx context.Context, q *gen.Queries, id uuid.UUID) error {
	if _, err := q.LockTasksOfMember(ctx, id); err != nil {
		return err
	}
	_, err := q.LockMemberToRemove(ctx, id)
	return notFound(err)
}

func (r *MemberRepository) Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if actor != id {
		if _, err := q.HoldOwner(ctx, actor); err != nil {
			return notFound(err)
		}
	}
	if err := holdToRemove(ctx, q, id); err != nil {
		return err
	}
	for _, step := range []func() error{
		func() error { return q.ClearTasksAssignee(ctx, id) },
		func() error { return q.ClearTasksDeleter(ctx, id) },
		func() error { return q.ClearTaskPlacesDeleter(ctx, id) },
		func() error { return q.ClearTaskStepsDeleter(ctx, id) },
		func() error { return q.ClearTaskItemsDeleter(ctx, id) },
		func() error { return q.ClearOccurrencesActor(ctx, id) },
		// Before the credential, which says their address. Somebody who joins
		// with that invite, or uses a change to that address, holds its row while
		// they look whether the address is taken: the other way round, each
		// would wait for the other.
		func() error { return q.DeleteInvitesOfMember(ctx, id) },
		func() error { return q.DeleteEmailChangesOfMember(ctx, id) },
		func() error { return q.DeleteCredential(ctx, id) },
		func() error { return q.DeleteDevicesOfMember(ctx, id) },
		func() error { _, err := q.DeleteSessionsOfMember(ctx, id); return err },
		func() error { return q.DeletePasswordResetsOfMember(ctx, id) },
		// With the recovery codes and the sign-ins that wait for a code.
		func() error { _, err := q.DeleteTwoStep(ctx, id); return err },
		func() error { return q.DeleteTwoStepSetup(ctx, id) },
		func() error { return q.DeleteAgentTokensOfMember(ctx, id) },
		// The approvals first: they refer to the connections.
		func() error { return q.DeleteOAuthApprovalsOfMember(ctx, id) },
		func() error { return q.DeleteOAuthConnectionsOfMember(ctx, id) },
		func() error {
			return q.MarkMemberRemoved(ctx, gen.MarkMemberRemovedParams{At: at, Actor: actor, ID: id})
		},
	} {
		if err := step(); err != nil {
			return err
		}
	}
	return nil
}

func memberFromRow(m gen.GetMemberRow) store.Member {
	out := store.Member{
		ID: m.ID, Name: m.Name, Colour: m.Colour, Language: m.Language,
		Owner: m.Owner, CreatedAt: m.CreatedAt, UpdatedAt: m.UpdatedAt, Version: m.Version,
	}
	if m.TimeFormat != nil {
		out.TimeFormat = *m.TimeFormat
	}
	return out
}
