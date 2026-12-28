package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
)

// ErrTasksBusy is returned by TaskRepository.Lock when the lock could not be
// had within the bounded wait: other requests are adding open tasks. Nothing
// was changed; trying again later is right.
var ErrTasksBusy = errors.New("the tasks are busy")

// ErrMemberNotFound is returned when a task names, as its assignee, someone
// who is not a member.
var ErrMemberNotFound = errors.New("no such member")

// ErrTaskPlaceNotFound is returned when a task names a place that is not a
// current one, or is Home.
var ErrTaskPlaceNotFound = errors.New("no such place for the task")

// ErrTaskItemNotFound is returned when a task names an item that is not a
// current one.
var ErrTaskItemNotFound = errors.New("no such item for the task")

// ErrTaskStepNotFound is returned when a step is not a current one of its task.
var ErrTaskStepNotFound = errors.New("no such step of the task")

// ErrOpenOccurrenceExists is returned when an occurrence would be opened, or
// brought back, for a task that already has an open one.
var ErrOpenOccurrenceExists = errors.New("the task already has an open occurrence")

// ErrOccurrenceNotOpen is returned by OccurrenceRepository.Close for an
// occurrence that is not open, and by Reopen for one that is neither done
// nor discarded.
var ErrOccurrenceNotOpen = errors.New("the occurrence is not in the state the change needs")

// Task is a task's definition.
type Task struct {
	ID    uuid.UUID
	Title string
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
	// Places are the places it is done at, in the order the member chose.
	Places []TaskPlace
	// Steps are its steps, in the order the member chose.
	Steps []TaskStep
	// Paused is true while the task is paused: a repeating task with no open
	// occurrence, never brought up to date until it is resumed.
	Paused    bool
	CreatedAt time.Time
	UpdatedAt time.Time
}

// TaskStep is one step of a task.
type TaskStep struct {
	ID   uuid.UUID
	Text string
	// Ticked says whether it is ticked for the task's open occurrence; false
	// when none is open.
	Ticked bool
}

// ListedTask is a task with what a row of a list shows of it: its member,
// when it has one.
type ListedTask struct {
	Task     Task    // without its notes: a list does not show them
	Assignee *Member // ID, Name and Colour only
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
}

// TaskRepository stores the tasks. A deleted task is never returned nor
// changed: every method answers ErrNotFound for it.
type TaskRepository interface {
	// Lock holds the lock on the tasks until the transaction ends. Every change
	// that can add an open task (create, edit, undo) and the deletion of a
	// place take it first, before any row: the count of open tasks is still
	// true when the change writes, and the locks are always taken in one order.
	// It waits a few seconds at most, then returns ErrTasksBusy.
	Lock(ctx context.Context) error
	// CountOpen returns how many tasks have an open occurrence.
	CountOpen(ctx context.Context) (int, error)
	// CountPaused returns how many tasks are paused.
	CountPaused(ctx context.Context) (int, error)
	// Create stores a new task, at no place and with no steps. It returns ErrMemberNotFound when
	// the assignee is not there.
	Create(ctx context.Context, id uuid.UUID, f TaskFields, at time.Time) (Task, error)
	// Get returns the task, or ErrNotFound.
	Get(ctx context.Context, id uuid.UUID) (Task, error)
	// GetForUpdate returns the task, as Get but without its Places and Steps, and holds
	// its row until the transaction ends. Every change to a task or to its
	// occurrences takes it first, for each task of a walk: those are
	// read only where they are needed (PlacesOf, StepsOf, or Get).
	GetForUpdate(ctx context.Context, id uuid.UUID) (Task, error)
	// Update replaces the task's definition, and returns it without its Places
	// and Steps, which it leaves alone. It returns ErrNotFound or ErrMemberNotFound as Get
	// and Create do.
	Update(ctx context.Context, id uuid.UUID, f TaskFields, at time.Time) (Task, error)
	// Pause marks the task paused since at, and Resume running again. Neither
	// touches its occurrences. Both return ErrNotFound as Get does.
	Pause(ctx context.Context, id uuid.UUID, at time.Time) (Task, error)
	Resume(ctx context.Context, id uuid.UUID) (Task, error)
	// PlacesOf returns the places the task is at, in their order.
	PlacesOf(ctx context.Context, id uuid.UUID) ([]TaskPlace, error)
	// SetPlaces puts the task at the places, each given once, in that order,
	// in place of those it was at; at none after an empty list. The caller
	// holds the tasks lock, the task's row and the member's (by). It holds the
	// places' rows, in id order, before it changes a link, and returns
	// ErrTaskPlaceNotFound when one is Home or not a current place.
	SetPlaces(ctx context.Context, id uuid.UUID, places []uuid.UUID, by uuid.UUID, at time.Time) error
	// StepsOf returns the task's steps, in their order.
	StepsOf(ctx context.Context, id uuid.UUID) ([]TaskStep, error)
	// SetSteps makes the steps those of the task, in that order, in place of
	// those it had; it has none after an empty list. One whose id is a current
	// step of the task keeps its ticks. The caller holds the task's row and the
	// member's (by), and gives each id once. It returns ErrTaskStepNotFound for
	// the id of a step of another task, or of one taken away.
	SetSteps(ctx context.Context, id uuid.UUID, steps []TaskStep, by uuid.UUID, at time.Time) error
	// SetItems makes the items the ones the task names, each given once, in
	// place of those it named; it names none after an empty list. The caller
	// holds the task's row and the member's (by). It holds the items' rows,
	// in id order, before it changes a link, and returns ErrTaskItemNotFound
	// when one is not a current item.
	SetItems(ctx context.Context, id uuid.UUID, items []uuid.UUID, by uuid.UUID, at time.Time) error
	// ListNaming returns the tasks that name the item and are paused or have
	// an open occurrence, in no particular order.
	ListNaming(ctx context.Context, item uuid.UUID) ([]uuid.UUID, error)
	// Delete marks the task deleted by the member, at at, with its links to
	// places and items and its steps. The task and its occurrences are kept.
	Delete(ctx context.Context, id, by uuid.UUID, at time.Time) error
	// ListPaused returns the paused tasks, in no particular order.
	ListPaused(ctx context.Context) ([]ListedTask, error)
}

// Occurrence is one instance of a task.
type Occurrence struct {
	ID     uuid.UUID
	TaskID uuid.UUID
	State  schedule.State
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
// and the task's member when it has one.
type NowOccurrence struct {
	ID       uuid.UUID
	Due      schedule.Date
	Task     Task    // without its notes: Now does not show them
	Assignee *Member // ID, Name and Colour only
}

// OccurrenceRepository stores the occurrences.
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
	// kept. It returns ErrOccurrenceNotOpen when the occurrence is not open
	// or follows no other.
	DeleteNext(ctx context.Context, id uuid.UUID) error
	// Get returns the occurrence, or ErrNotFound. That of a deleted task is
	// returned: the caller reads the task, which is not found.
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
	// ErrOccurrenceNotOpen when the occurrence is not open.
	Close(ctx context.Context, id uuid.UUID, a Action) error
	// Reopen brings a done or discarded occurrence back to open and clears
	// its recorded action. It returns ErrOccurrenceNotOpen when the
	// occurrence is in neither state, and
	// ErrOpenOccurrenceExists when its task has another open occurrence.
	Reopen(ctx context.Context, id uuid.UUID) error
	// SetTicked ticks the step for the open occurrence, or takes the tick away.
	// The caller holds the row of the task, which both are of.
	SetTicked(ctx context.Context, o Occurrence, step uuid.UUID, ticked bool, at time.Time) error
	// CopyTicks ticks, for the open occurrence to, the current steps that are
	// ticked for the occurrence from of the same task.
	CopyTicks(ctx context.Context, from, to uuid.UUID) error
	// ListOpen returns every open occurrence, in no particular order.
	ListOpen(ctx context.Context) ([]NowOccurrence, error)
}
