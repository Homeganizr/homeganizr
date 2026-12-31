package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
)

// Member is a person of the household.
type Member struct {
	ID       uuid.UUID
	Name     string
	Colour   string // a MemberColour of the API contract
	Language string // a Language of the API contract
	// TimeFormat is the time format the member chose (a TimeFormat of the
	// API contract), or "" while they have not chosen one.
	TimeFormat string
	Owner      bool
	CreatedAt  time.Time
	UpdatedAt  time.Time
	// Version is the database's count of the changes to what Me shows of the
	// member and their household (a member's own settings, the household's
	// time zone). It only goes up, in the order the changes commit.
	Version int64
}

// MemberPreferences are a member's own settings, as a change: "" leaves a
// setting as it is.
type MemberPreferences struct {
	Language   string // a Language of the API contract
	TimeFormat string // a TimeFormat of the API contract
}

// MemberProfile is how a member shows to the others, as a change: "" leaves
// a value as it is.
type MemberProfile struct {
	Name   string
	Colour string // a MemberColour of the API contract
}

// ErrColourTaken: another member has the colour.
var ErrColourTaken = errors.New("another member has this colour")

// NewMember is a member to create.
type NewMember struct {
	ID        uuid.UUID
	Name      string
	Colour    string
	Language  string
	Owner     bool
	CreatedAt time.Time
}

// ErrMembersBusy is returned by MemberRepository.Lock when the lock could not
// be had within the bounded wait: other requests are inviting or joining.
// Nothing was changed; trying again later is right.
var ErrMembersBusy = errors.New("the members are busy")

// MemberRepository stores the members. A removed member is never returned nor
// changed: every method answers ErrNotFound for them.
type MemberRepository interface {
	// Lock holds the lock on who belongs to the household until the
	// transaction ends. A change that adds a person (an invite, a join)
	// takes it before counting members and waiting invites, so the
	// household's ceiling holds when two such changes race. It waits a few
	// seconds at most, then returns ErrMembersBusy.
	Lock(ctx context.Context) error
	Create(ctx context.Context, m NewMember) (Member, error)
	Get(ctx context.Context, id uuid.UUID) (Member, error)
	// GetWithHousehold returns the member and the household in one
	// statement, so that the member's Version names exactly the pair it
	// returns. Two statements could show an old member with a new household.
	GetWithHousehold(ctx context.Context, id uuid.UUID) (Member, Household, error)
	// List returns the members, the oldest first.
	List(ctx context.Context) ([]Member, error)
	// UpdatePreferences changes the member's own settings: each one given
	// (not "") is written, the others keep their value.
	UpdatePreferences(ctx context.Context, id uuid.UUID, p MemberPreferences, at time.Time) (Member, error)
	// UpdateProfile changes the member's own name and colour: each one given
	// (not "") is written. ErrColourTaken when another member has the colour:
	// the transaction is then over. A change of colour holds Lock first, so
	// that a join, which takes the first free one, waits.
	UpdateProfile(ctx context.Context, id uuid.UUID, p MemberProfile, at time.Time) error
	// Advance makes the member's Version go up, for a change of what Me shows
	// that is kept elsewhere (their email).
	Advance(ctx context.Context, id uuid.UUID, at time.Time) error
	// Hold keeps the member's row from being removed until the transaction
	// ends, before a write that names them (an occurrence they act on, a
	// session of theirs). A removal under way is waited for; once it has
	// happened, Hold returns ErrNotFound. It takes the lock a foreign key
	// check takes, so it waits for nothing else. A change to tasks takes it
	// after the task's row.
	Hold(ctx context.Context, id uuid.UUID) error
	// HoldExclusive is Hold for a write that needs a count of the member's own
	// rows to be exact (their devices, their access tokens): it takes a
	// stronger lock (FOR NO KEY UPDATE), so two such writes for one member take
	// turns. A removal still waits for it, and the foreign-key checks of other
	// writes do not. The member's row comes first in a lock order that goes on
	// with the member's devices (by id), then their sessions: whatever ends
	// devices and sessions together takes them in that order
	// (DeviceRepository).
	HoldExclusive(ctx context.Context, id uuid.UUID) error
	// HandOver makes the member to the household's owner in place of from, in
	// one step for everyone else. ErrNotFound when from is not the owner, or
	// when to is not another current member. It takes from's row, then to's, so
	// it takes turns with a removal (Delete), which takes the rows of its actor
	// and of the member in that order. The caller holds Lock, which makes two
	// handovers take turns, then the household's row
	// (HouseholdRepository.HoldShared): a change of the time zone, which writes
	// every member's row, waits.
	HandOver(ctx context.Context, from, to uuid.UUID, at time.Time) error
	// HoldOwner keeps the member the owner until the transaction ends: a
	// handover waits. ErrNotFound when they are not the owner (any more). A
	// transaction that also writes the household's row writes that one first, in
	// the order of a handover.
	HoldOwner(ctx context.Context, id uuid.UUID) error
	// HoldToRemove takes the rows that Delete takes first, in its order, for a
	// check that has to hold until the member is deleted. ErrNotFound for the
	// owner, as Delete.
	HoldToRemove(ctx context.Context, id uuid.UUID) error
	// Delete removes the member and erases what says who they were: their name,
	// how they sign in, their devices, sessions, links and agent tokens, the
	// invite that waits at their address, every withdrawn one, and a change of
	// email to their address that another member asked for. Their row
	// stays, emptied, for what refers to it. Their tasks are left to nobody, and
	// the occurrences they acted on name nobody. It first holds the rows of the tasks given to them, then
	// the member's row: the caller holds the tasks lock (TaskRepository.Lock)
	// before, so the locks follow the one order every change to tasks follows. It never deletes the owner (the database
	// refuses it too). The actor is the owner, or the member themselves. It
	// returns ErrNotFound for the owner, and when another actor is not the
	// owner.
	Delete(ctx context.Context, id, actor uuid.UUID, at time.Time) error
}
