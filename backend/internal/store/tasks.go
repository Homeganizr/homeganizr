package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
)

// ErrTasksBusy is returned by TaskRepository.Lock when the household's lock
// on its open tasks could not be had within the bounded wait (other requests
// of the household are adding open tasks), and by
// RollForwardLock.Hold when another caller kept the
// household's roll-forward lock past it. Nothing was changed; trying again
// later is right.
var ErrTasksBusy = errors.New("the household's tasks are busy")

// ErrMemberNotFound is returned when a task names, as its assignee, a member
// the household does not have (another household's member looks the same).
var ErrMemberNotFound = errors.New("no such member in the household")

// ErrTaskPlaceNotFound is returned when a task names a place the household does
// not have (another household's place looks the same).
var ErrTaskPlaceNotFound = errors.New("no such place in the household")

// ErrOpenOccurrenceExists is returned when an occurrence would be opened, or
// brought back, for a task that already has an open one.
var ErrOpenOccurrenceExists = errors.New("the task already has an open occurrence")

// ErrOccurrenceNotOpen is returned by OccurrenceRepository.Close for an
// occurrence that is not open, and by Reopen for one that is neither done
// nor discarded.
var ErrOccurrenceNotOpen = errors.New("the occurrence is not in the state the change needs")

// Task is a task's definition.
type Task struct {
	ID          uuid.UUID
	HouseholdID uuid.UUID
	Title       string
	// Notes is "" when the task has none.
	Notes    string
	Schedule schedule.Schedule
	// Policy is what happens when an occurrence's day passes.
	Policy schedule.MissPolicy
	// TimeOfDay is the time within the day every occurrence of the task is
	// due at, on the household's clock; zero for none. It only orders a day's
	// tasks.
	TimeOfDay schedule.TimeOfDay
	// AssigneeID is the member it is given to; nil for nobody.
	AssigneeID *uuid.UUID
	// PlaceID is the place it is given to; nil for none.
	PlaceID *uuid.UUID
	// RoomID is the room PlaceID is in (the same id when it is a room); nil
	// without a place.
	RoomID *uuid.UUID
	// Paused is true while the task is paused: a repeating task with no open
	// occurrence, never brought up to date until it is resumed.
	Paused    bool
	CreatedAt time.Time
	UpdatedAt time.Time
}

// ListedTask is a task with what a row of a list shows of it: its member,
// place and the room of that place when it has them.
type ListedTask struct {
	Task     Task    // without its notes: a list does not show them
	Assignee *Member // ID, Name and Colour only
	Room     *Room   // ID and Name only
	Place    *TaskPlace
}

// TaskFields is a task's definition as it is written, to create a task or to
// replace one: every field is written. A zero Policy writes the default of
// the schedule's kind.
type TaskFields struct {
	Title      string
	Notes      string // "" for none
	Schedule   schedule.Schedule
	Policy     schedule.MissPolicy
	TimeOfDay  schedule.TimeOfDay // zero for none
	AssigneeID *uuid.UUID
	PlaceID    *uuid.UUID
}

// TaskRepository stores the tasks of the transaction's household.
type TaskRepository interface {
	// Lock holds the household's lock on its tasks until the transaction
	// ends. Every change that can add an open task (create, edit, undo) and
	// the deletion of a place take it first, before any row: the count of open
	// tasks is still true when the change writes, and the locks are always
	// taken in one order. It waits a few seconds at most, then returns
	// ErrTasksBusy.
	Lock(ctx context.Context) error
	// CountOpen returns how many tasks of the household have an open
	// occurrence.
	CountOpen(ctx context.Context) (int, error)
	// CountPaused returns how many tasks of the household are paused.
	CountPaused(ctx context.Context) (int, error)
	// Create stores a new task. It returns ErrMemberNotFound or
	// ErrTaskPlaceNotFound when the assignee or the place is not the household's.
	Create(ctx context.Context, id uuid.UUID, f TaskFields, at time.Time) (Task, error)
	// Get returns the task, or ErrNotFound for a task of another household
	// and for a deleted task: no method returns a deleted task.
	Get(ctx context.Context, id uuid.UUID) (Task, error)
	// GetForUpdate returns the task, as Get but without its RoomID, and holds
	// its row until the transaction ends. Every change to a task or to its
	// occurrences takes it first, for each task of a walk: the room is looked
	// up only where it is needed (PlaceRepository.RoomOf, or Get).
	GetForUpdate(ctx context.Context, id uuid.UUID) (Task, error)
	// Update replaces the task's definition. It returns ErrNotFound,
	// ErrMemberNotFound or ErrTaskPlaceNotFound as Get and Create do.
	Update(ctx context.Context, id uuid.UUID, f TaskFields, at time.Time) (Task, error)
	// Pause marks the task paused since at, and Resume running again. Neither
	// touches its occurrences. Both return ErrNotFound as Get does.
	Pause(ctx context.Context, id uuid.UUID, at time.Time) (Task, error)
	Resume(ctx context.Context, id uuid.UUID) (Task, error)
	// Delete marks the task deleted by the member, at at. The task and its
	// occurrences are kept, and no method returns them again. It returns
	// ErrNotFound as Get does.
	Delete(ctx context.Context, id, by uuid.UUID, at time.Time) error
	// ListPaused returns the household's paused tasks, in no particular
	// order.
	ListPaused(ctx context.Context) ([]ListedTask, error)
}

// Occurrence is one instance of a task.
type Occurrence struct {
	ID          uuid.UUID
	HouseholdID uuid.UUID
	TaskID      uuid.UUID
	State       schedule.State
	// Due is its date (the scheduled day or the deadline); zero for none.
	Due schedule.Date
	// For a state change: the day it took effect in the household's time
	// zone, the member who acted (nil when nobody did) and when. Zero while
	// open.
	ActedOn schedule.Date
	ActedBy *uuid.UUID
	ActedAt time.Time
	// FollowsID is the occurrence whose completion or discard opened this
	// one; nil when no action did (a task's first occurrence, one an edit
	// opened).
	FollowsID *uuid.UUID
	CreatedAt time.Time
}

// TaskCompletion is the household day a task was completed and the current
// member who did it, if that member still belongs to the household.
type TaskCompletion struct {
	Date     schedule.Date
	MemberID *uuid.UUID
}

// Action is a state change of an open occurrence.
type Action struct {
	State schedule.State // Done, Discarded, Expired or Superseded
	On    schedule.Date  // the day it took effect, in the household's time zone
	By    *uuid.UUID     // the member who acted; nil when nobody did
	At    time.Time
}

// ClosedOccurrence is an occurrence stored directly in the state it ended
// in, never having been open in storage: one a task was brought up to date
// past (an occurrence missed while nobody looked). Nobody acted on it.
type ClosedOccurrence struct {
	ID    uuid.UUID
	Due   schedule.Date
	State schedule.State // Expired or Superseded
	On    schedule.Date  // the day its state took effect
}

// MaxRecorded is the most occurrences one OccurrenceRepository.Record
// stores: what the engine records for a task brought up to date after the
// longest absence (a year of days), with one to spare.
const MaxRecorded = schedule.RecordWindowDays + 1

// NowOccurrence is an open occurrence with what Now shows of it: its task,
// and the task's member, place and room when it has them.
type NowOccurrence struct {
	ID       uuid.UUID
	Due      schedule.Date
	Task     Task    // without its notes: Now does not show them
	Assignee *Member // ID, Name and Colour only
	Room     *Room   // ID and Name only
	Place    *TaskPlace
}

// OccurrenceRepository stores the occurrences of the transaction's
// household.
type OccurrenceRepository interface {
	// Open stores a new open occurrence of the task, dated due (zero for
	// none). It returns ErrOpenOccurrenceExists when the task has one.
	Open(ctx context.Context, id, taskID uuid.UUID, due schedule.Date, at time.Time) (Occurrence, error)
	// OpenNext stores the open occurrence that completing or discarding the
	// occurrence follows set, as Open does, and records that it follows it.
	OpenNext(ctx context.Context, id, taskID, follows uuid.UUID, due schedule.Date, at time.Time) (Occurrence, error)
	// Following returns the occurrence that completing or discarding the
	// occurrence id set, whatever its state now, or ErrNotFound when that
	// action set none.
	Following(ctx context.Context, id uuid.UUID) (Occurrence, error)
	// DeleteNext removes an open occurrence that an action set, when the
	// action is undone: it was never anybody's to do, so nothing of it is
	// kept. It returns ErrOccurrenceNotOpen when the occurrence is not open,
	// follows no other, or is not the household's.
	DeleteNext(ctx context.Context, id uuid.UUID) error
	// Get returns the occurrence, or ErrNotFound for one of another
	// household.
	Get(ctx context.Context, id uuid.UUID) (Occurrence, error)
	// GetOpen returns the task's open occurrence, or ErrNotFound when it has
	// none.
	GetOpen(ctx context.Context, taskID uuid.UUID) (Occurrence, error)
	// ListCompletions returns up to three completions of a task, newest first.
	ListCompletions(ctx context.Context, taskID uuid.UUID) ([]TaskCompletion, error)
	// Latest returns the task's most recently created occurrence, or
	// ErrNotFound when it has none.
	Latest(ctx context.Context, taskID uuid.UUID) (Occurrence, error)
	// Record stores occurrences of the task that were never open in storage,
	// in the state each ended in, by nobody, created at at (OpenOccurrence's
	// clock). Each has a date, and there are at most MaxRecorded.
	Record(ctx context.Context, taskID uuid.UUID, closed []ClosedOccurrence, at time.Time) error
	// Close records the action on the occurrence. It returns
	// ErrOccurrenceNotOpen when the occurrence is not open (or not the
	// household's).
	Close(ctx context.Context, id uuid.UUID, a Action) error
	// Reopen brings a done or discarded occurrence back to open and clears
	// its recorded action. It returns ErrOccurrenceNotOpen when the
	// occurrence is in neither state (or not the household's), and
	// ErrOpenOccurrenceExists when its task has another open occurrence.
	Reopen(ctx context.Context, id uuid.UUID) error
	// ListOpen returns every open occurrence of the household, in no
	// particular order.
	ListOpen(ctx context.Context) ([]NowOccurrence, error)
}
