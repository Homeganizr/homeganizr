package service

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a request about tasks is refused. The handler turns each into its
// answer; none of them is a failure of the server. A schedule the engine
// refuses is its *schedule.ValidationError.
var (
	ErrTitleBlank         = errors.New("the task title is empty once trimmed, or shows no visible character")
	ErrTitleTooLong       = errors.New("the task title is longer than 120 characters")
	ErrTitleUnusable      = errors.New("the task title holds control, separator or invisible formatting characters")
	ErrNotesTooLong       = errors.New("the task notes are longer than 2000 characters")
	ErrNotesUnusable      = errors.New("the task notes hold control characters other than line breaks, or invisible formatting characters")
	ErrInvalidTimeOfDay   = errors.New("the task's time of day is not a time written HH:MM from 00:00 to 23:59")
	ErrTimeOfDayUndated   = errors.New("a one-off task with no date cannot have a time of day")
	ErrAssigneeNotFound   = errors.New("the task's member is not a member of the household")
	ErrTaskPlaceNotFound  = errors.New("the task names a place that is not a place of the household it can be at")
	ErrTooManyTaskPlaces  = errors.New("the task names more places than a task can")
	ErrTooManyTaskSteps   = errors.New("the task has more steps than a task can")
	ErrTaskItemNotFound   = errors.New("the task names an item that is not an item of the household")
	ErrTooManyTaskItems   = errors.New("the task names more items than a task can")
	ErrTooManyTasks       = errors.New("the household already has the most tasks with something to do it can have")
	ErrTasksBusy          = errors.New("the household's tasks are being added by other requests: try again")
	ErrTaskNotFound       = errors.New("there is no such task in the household")
	ErrOccurrenceNotFound = errors.New("there is no such occurrence in the household")
	ErrOccurrenceNotOpen  = errors.New("the occurrence is no longer open")
	ErrCannotUndo         = errors.New("the occurrence cannot be brought back")
)

const (
	// MaxOpenTasks is the most tasks with an open occurrence a household can
	// have.
	MaxOpenTasks = 1000
	// MaxTaskPlaces is the most places a task can be at.
	MaxTaskPlaces = 10
	// MaxTaskSteps is the most steps a task can have.
	MaxTaskSteps = 20
	// MaxTaskItems is the most items a task can name.
	MaxTaskItems = 20
	// DefaultUndoWindow is how long after it was completed or discarded an
	// occurrence can be brought back: the 6 seconds the app shows, and room
	// for a slow connection.
	DefaultUndoWindow = 10 * time.Second
	// maxTitleChars is the longest task title, in characters.
	maxTitleChars = 120
	// maxStepChars is the longest text of a step, in characters.
	maxStepChars = 120
	// maxNotesChars is the longest task notes, in characters.
	maxNotesChars = 2000
)

// TaskInput is a task's definition as a member gives it, to create a task
// or to replace one. Every field is given: an empty one means none. A zero
// Policy is the default of the schedule's kind when creating, and the
// task's own policy when editing.
type TaskInput struct {
	Title    string
	Notes    string
	Schedule schedule.Schedule
	Policy   schedule.MissPolicy
	// TimeOfDay is the task's time of day as sent, HH:MM; nil for none.
	TimeOfDay  *string
	AssigneeID *uuid.UUID
	// PlaceIDs are the places to put it at, in their order: any place except
	// Home. nil is no place for a new task, and leaves an edited one at the
	// places it has.
	PlaceIDs *[]uuid.UUID
	// Steps are its steps, in their order. nil is no step for a new task, and
	// leaves an edited one with the steps it has.
	Steps *[]StepInput
	// ItemIDs are the items it names, in place of any it named. nil is no item
	// for a new task, and leaves an edited one with the items it has.
	ItemIDs *[]uuid.UUID
}

// StepInput is one step as a member gives it.
type StepInput struct {
	// ID is the step it was: it keeps its ticks. nil for a new one. So is the
	// id of anything but a current step of the task, and one given a second
	// time: another member may have taken the step away meanwhile.
	ID   *uuid.UUID
	Text string
}

// Now is what the household has to do now: its day, and the open
// occurrences in the three sections of the Now screen, each in its order.
type Now struct {
	Today     schedule.Date
	DueToday  []store.NowOccurrence
	StillOpen []store.NowOccurrence
	AnyTime   []store.NowOccurrence
}

// TaskService creates, reads and edits the tasks of the signed-in member's
// household, and completes, discards and brings back their occurrences. Any
// member may do any of it.
type TaskService struct {
	Tasks       store.TaskRepository
	Occurrences store.OccurrenceRepository
	Households  store.HouseholdRepository
	// Members holds the acting member's row before a change writes
	// (store.MemberRepository's Hold), so that a member removed meanwhile
	// is refused as signed out rather than meeting a foreign key error.
	Members MemberHold
	// Items reads the items a task names (ItemService). Nil shows none.
	Items TaskItems
	Tx    Transactor
	// Now is the clock; "today" is its date in the household's time zone.
	Now func() time.Time
	// Events tells the household's open screens that the tasks changed. Nil
	// publishes nothing.
	Events events.Publisher
	// Limiter limits the writes of one member (every operation that changes
	// something). Nil limits nothing.
	Limiter *MemberLimiter
	// UndoWindow is how long after the action an undo is accepted.
	UndoWindow time.Duration

	walks turns // one walk at a time
}

// GetNow returns the household's open occurrences in the sections of Now,
// each in its order (see dueOrder). An occurrence dated later than today is
// in none of them.
//
// What it answers is up to date on today: when a task the roll-forward job
// has not reached yet is due (an auto-discard occurrence whose day has
// passed, a calendar occurrence a newer date has replaced), the household is
// walked first, by the same code as the job, and every open screen of the
// household is told. Reading the open occurrences is all it costs when
// nothing is due, which is almost always: the engine decides in memory, and
// no lock is taken. A walk another caller is running is waited for (at most
// a few seconds; past that ErrTasksBusy), not repeated. An occurrence still
// due after the walk, because its task could not be brought up to date, is
// left out of the answer and logged at Error: never shown stale.
func (s *TaskService) GetNow(ctx context.Context) (Now, error) {
	if _, ok := auth.From(ctx); !ok {
		return Now{}, errNotSignedIn
	}
	var now Now
	today, loc, open, err := s.readCurrent(ctx, nil)
	if err != nil {
		return Now{}, err
	}
	now.Today = today
	now.DueToday, now.StillOpen, now.AnyTime = []store.NowOccurrence{}, []store.NowOccurrence{}, []store.NowOccurrence{}
	for _, o := range open {
		switch schedule.NowSection(engineTask(o.Task), &schedule.Occurrence{Due: o.Due}, now.Today) {
		case schedule.Today:
			now.DueToday = append(now.DueToday, o)
		case schedule.StillOpen:
			now.StillOpen = append(now.StillOpen, o)
		case schedule.AnyTime:
			now.AnyTime = append(now.AnyTime, o)
		case schedule.NotNow:
		}
	}
	// Every section: the earliest date first (one date, today, for Today),
	// then within a date in the order the entries are due (byDue). Any
	// time: deadlines first, then no date, the oldest first.
	due := newDueOrder(loc)
	slices.SortFunc(now.DueToday, due.compare)
	slices.SortFunc(now.StillOpen, due.compare)
	slices.SortFunc(now.AnyTime, func(a, b store.NowOccurrence) int {
		switch {
		case a.Due.IsZero() != b.Due.IsZero():
			if a.Due.IsZero() {
				return 1
			}
			return -1
		case !a.Due.IsZero():
			return due.compare(a, b)
		}
		return byCreation(a, b)
	})
	return now, nil
}

// readCurrent returns the household's day, its time zone and its open
// occurrences, brought up to date on that day first: the read Now, Upcoming
// and the list of tasks share. See GetNow for what bringing up to date costs
// and does. also, when not nil, runs in the read that is answered, which is
// one snapshot (readOpen): what it reads is of the same moment as the open
// occurrences.
func (s *TaskService) readCurrent(ctx context.Context, also func(ctx context.Context) error) (schedule.Date, *time.Location, []store.NowOccurrence, error) {
	var today schedule.Date
	var open []store.NowOccurrence
	var loc *time.Location
	for walks := 0; ; walks++ {
		var err error
		if today, loc, open, err = s.readOpen(ctx, also); err != nil {
			return schedule.Date{}, nil, nil, err
		}
		if !anyDue(open, today) {
			break
		}
		// A second walk finds something due only if the day turned during
		// the first, or a task failed again; after it, what is still due is
		// left out.
		if walks == 2 {
			open = s.leaveOutDue(ctx, open, today)
			break
		}
		w, err := s.walk(ctx)
		if err != nil {
			return schedule.Date{}, nil, nil, err
		}
		if w.failed > 0 {
			walks = 1 // what failed now will fail again: one more read, then leave it out
		}
	}
	return today, loc, open, nil
}

// dueOrder orders dated occurrences on Now: the earliest date first, then
// within a date by the moment each is due in the household's time zone
// (schedule.DueMoment: its time of day, or without one the end of its day),
// then by the time as given (two times the clocks jumped over share a
// moment), then by creation, the oldest task first. A time of day only
// orders: which section an occurrence is in depends on its date alone.
type dueOrder struct {
	loc *time.Location
	// moments caches each date and time's moment: a section holds many
	// occurrences of one date, often without a time.
	moments map[dueKey]time.Time
}

type dueKey struct {
	date schedule.Date
	at   schedule.TimeOfDay
}

func newDueOrder(loc *time.Location) dueOrder {
	return dueOrder{loc: loc, moments: map[dueKey]time.Time{}}
}

func (d dueOrder) moment(o store.NowOccurrence) time.Time {
	k := dueKey{o.Due, o.Task.TimeOfDay}
	m, ok := d.moments[k]
	if !ok {
		m = schedule.DueMoment(o.Due, o.Task.TimeOfDay, d.loc)
		d.moments[k] = m
	}
	return m
}

func (d dueOrder) compare(a, b store.NowOccurrence) int {
	return cmp.Or(
		a.Due.Compare(b.Due),
		d.moment(a).Compare(d.moment(b)),
		a.Task.TimeOfDay.Compare(b.Task.TimeOfDay),
		byCreation(a, b),
	)
}

// anyDue reports whether a task among open is due to be brought up to date.
func anyDue(open []store.NowOccurrence, today schedule.Date) bool {
	for _, o := range open {
		if isDue(o.Task, o.Due, today) {
			return true
		}
	}
	return false
}

// leaveOutDue returns open without the occurrences still due to be brought up
// to date, logging each at Error: their tasks could not be.
func (s *TaskService) leaveOutDue(ctx context.Context, open []store.NowOccurrence, today schedule.Date) []store.NowOccurrence {
	kept := open[:0:0]
	for _, o := range open {
		if !isDue(o.Task, o.Due, today) {
			kept = append(kept, o)
			continue
		}
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "occurrence left out: its task could not be brought up to date",
			slog.String(observability.KeyTaskID, o.Task.ID.String()), slog.String(observability.KeyOccurrenceID, o.ID.String()))
	}
	return kept
}

// byCreation orders by when the task was created, then by id (version 7
// ids follow creation too).
func byCreation(a, b store.NowOccurrence) int {
	return cmp.Or(a.Task.CreatedAt.Compare(b.Task.CreatedAt), slices.Compare(a.Task.ID[:], b.Task.ID[:]))
}

// TaskDetail is the task definition and its recent completions for the editor.
type TaskDetail struct {
	store.Task
	// Items are the items it names, by name.
	Items []LocatedItem
	// Open is its open occurrence, which its steps are ticked for; the nil id
	// when none is open.
	Open       uuid.UUID
	DoneBefore []store.TaskCompletion
}

// Get returns an editor's task and completions from the same snapshot.
// A task that is not the household's is ErrTaskNotFound.
func (s *TaskService) Get(ctx context.Context, id uuid.UUID) (TaskDetail, error) {
	if _, ok := auth.From(ctx); !ok {
		return TaskDetail{}, errNotSignedIn
	}
	var detail TaskDetail
	err := s.Tx.DoSnapshot(ctx, func(ctx context.Context) error {
		task, err := s.Tasks.Get(ctx, id)
		if errors.Is(err, store.ErrNotFound) {
			return ErrTaskNotFound
		}
		if err != nil {
			return err
		}
		detail.Task = task
		if detail.Items, err = s.itemsOf(ctx, id); err != nil {
			return err
		}
		if detail.Open, err = s.openID(ctx, id); err != nil {
			return err
		}
		detail.DoneBefore, err = s.Occurrences.ListCompletions(ctx, id)
		return err
	})
	return detail, err
}

// SavedTask is a task just created or edited, and the first day it will be
// on Now when that is later than today: zero when the task is on Now today
// (in any section) or has nothing open. It is worked out in the save's
// transaction, from the occurrence the save opened or kept.
type SavedTask struct {
	store.Task
	// Items are the items it names, by name.
	Items []LocatedItem
	// Open is its open occurrence, as TaskDetail's.
	Open           uuid.UUID
	ShowsOnNowFrom schedule.Date
}

// openID is the id of the task's open occurrence; the nil id when it has none.
func (s *TaskService) openID(ctx context.Context, task uuid.UUID) (uuid.UUID, error) {
	open, err := s.openOf(ctx, task)
	if err != nil || open == nil {
		return uuid.Nil, err
	}
	return open.ID, nil
}

// showsOnNowFrom is SavedTask.ShowsOnNowFrom for task t whose open
// occurrence is open (nil when none) on today: the occurrence's date when
// Now does not show it yet, since a dated occurrence is on Now from its date.
func showsOnNowFrom(t store.Task, open *schedule.Occurrence, today schedule.Date) schedule.Date {
	if open == nil || schedule.NowSection(engineTask(t), open, today) != schedule.NotNow {
		return schedule.Date{}
	}
	return open.Due
}

// Create creates a task and its open occurrence. It refuses a title or
// notes that break their rules (ErrTitle*, ErrNotes*), a schedule the engine
// refuses on today (*schedule.ValidationError: a date before today), a
// member or place that is not the household's (ErrAssigneeNotFound,
// ErrTaskPlaceNotFound), more than MaxTaskPlaces places
// (ErrTooManyTaskPlaces), more than MaxTaskItems items (ErrTooManyTaskItems)
// or one that is not the household's (ErrTaskItemNotFound), more than
// MaxTaskSteps steps (ErrTooManyTaskSteps) or one whose text breaks the rules
// (*StepTextError), and a household
// that has MaxOpenTasks open tasks already (ErrTooManyTasks).
func (s *TaskService) Create(ctx context.Context, in TaskInput) (SavedTask, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return SavedTask{}, errNotSignedIn
	}
	if err := s.allow(ctx, id.MemberID); err != nil {
		return SavedTask{}, err
	}
	fields, err := cleanTask(in)
	if err != nil {
		return SavedTask{}, err
	}
	places, err := cleanTaskPlaces(in.PlaceIDs)
	if err != nil {
		return SavedTask{}, err
	}
	items, err := cleanTaskItems(in.ItemIDs)
	if err != nil {
		return SavedTask{}, err
	}
	steps, err := cleanTaskSteps(in.Steps)
	if err != nil {
		return SavedTask{}, err
	}
	if fields.Policy == 0 {
		fields.Policy = schedule.DefaultMissPolicy(fields.Schedule.Kind)
	}
	fields.Policy = policyFor(fields.Schedule, fields.Policy)
	taskID, err := uuid.NewV7()
	if err != nil {
		return SavedTask{}, fmt.Errorf("task id: %w", err)
	}
	occurrenceID, err := uuid.NewV7()
	if err != nil {
		return SavedTask{}, fmt.Errorf("occurrence id: %w", err)
	}
	var task SavedTask
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		if err := s.lock(ctx); err != nil {
			return err
		}
		if err := s.holdActor(ctx, id); err != nil {
			return err
		}
		// The clock is read once the lock is held: what is recorded is the
		// moment the change is made, not when it started waiting.
		now := s.now()
		today, err := s.today(ctx, now)
		if err != nil {
			return err
		}
		fields.Schedule, err = schedule.ResolveNewSchedule(fields.Schedule, today)
		if err != nil {
			return err
		}
		res, err := schedule.Create(engineTask(store.Task{Schedule: fields.Schedule, Policy: fields.Policy}), today)
		if err != nil {
			return err
		}
		if err := s.checkRoom(ctx); err != nil {
			return err
		}
		task.Task, err = s.Tasks.Create(ctx, taskID, fields, now)
		if err != nil {
			return taskReference(err)
		}
		if task.Places, err = s.putAt(ctx, task.ID, places, id.MemberID, now); err != nil {
			return err
		}
		if task.Items, err = s.nameItems(ctx, task.ID, items, id.MemberID, now); err != nil {
			return err
		}
		if err := s.setSteps(ctx, task.ID, steps, id.MemberID, now); err != nil {
			return err
		}
		if task.Steps, err = s.Tasks.StepsOf(ctx, task.ID); err != nil {
			return err
		}
		if res.Open == nil { // Create always opens one
			return errNothingOpened
		}
		task.Open, task.ShowsOnNowFrom = occurrenceID, showsOnNowFrom(task.Task, res.Open, today)
		_, err = s.Occurrences.Open(ctx, occurrenceID, task.ID, res.Open.Due, now)
		return err
	})
	if err != nil {
		return SavedTask{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "task created",
		slog.String(observability.KeyTaskID, task.ID.String()), slog.String(observability.KeyOccurrenceID, occurrenceID.String()))
	s.publish(ctx)
	return task, nil
}

// policyFor is the miss policy stored for a task with schedule sch given
// policy p: p, except that a one-off task with no date always stays until
// handled (it has no day to pass), whatever was sent.
func policyFor(sch schedule.Schedule, p schedule.MissPolicy) schedule.MissPolicy {
	if sch.Kind == schedule.OneOffKind && sch.OneOff.Mode == schedule.NoDate {
		return schedule.StaysUntilHandled
	}
	return p
}

// errNothingOpened: the engine started a task without an occurrence, which
// it never does.
var errNothingOpened = errors.New("the scheduling engine opened no occurrence for a new task")

// errUnstoredClosure: the engine asked to close the stored open occurrence
// of a task that has none, which it never does.
var errUnstoredClosure = errors.New("the scheduling engine closed an open occurrence the task does not have")

// Update replaces a task's definition. The task is first brought up to date
// on today, as the roll-forward job would. A paused task stays paused and
// nothing is opened for it, whatever changes (the engine's Edit); its new
// schedule is still checked, and must stay repeating. A schedule equal to the stored
// one is not checked again and leaves the occurrence alone. A different one
// follows Create's date rule; the open occurrence, if any, is closed as
// superseded on today by the member, and a new one opens (the engine's Edit,
// with its one exception for the interval or end date of a task that repeats
// after completion). A different miss policy applies at once to the open
// occurrence. A zero Policy keeps the task's own, and so do its places
// without PlaceIDs, its items without ItemIDs and its steps without Steps, as
// they are under the lock. A step that stays keeps its tick, also when the
// change of schedule replaces the open occurrence. Opening one where none was open counts against MaxOpenTasks. A task that is not the household's is
// ErrTaskNotFound; the other refusals are Create's.
func (s *TaskService) Update(ctx context.Context, taskID uuid.UUID, in TaskInput) (SavedTask, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return SavedTask{}, errNotSignedIn
	}
	if err := s.allow(ctx, id.MemberID); err != nil {
		return SavedTask{}, err
	}
	fields, err := cleanTask(in)
	if err != nil {
		return SavedTask{}, err
	}
	places, err := cleanTaskPlaces(in.PlaceIDs)
	if err != nil {
		return SavedTask{}, err
	}
	items, err := cleanTaskItems(in.ItemIDs)
	if err != nil {
		return SavedTask{}, err
	}
	steps, err := cleanTaskSteps(in.Steps)
	if err != nil {
		return SavedTask{}, err
	}
	var task SavedTask
	var opened uuid.UUID
	var rolled bool
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		// The household's lock, then the task's row: the one order every
		// change takes them in.
		if err := s.lock(ctx); err != nil {
			return err
		}
		old, err := s.Tasks.GetForUpdate(ctx, taskID)
		if errors.Is(err, store.ErrNotFound) {
			return ErrTaskNotFound
		}
		if err != nil {
			return err
		}
		if err := s.holdActor(ctx, id); err != nil {
			return err
		}
		now := s.now()
		today, err := s.today(ctx, now)
		if err != nil {
			return err
		}
		// Brought up to date first, by nobody, as the job would have: what
		// the edit then closes is the member's doing.
		stored, err := s.openOf(ctx, taskID)
		if err != nil {
			return err
		}
		if stored, rolled, err = s.rollTask(ctx, old, stored, today, now); err != nil {
			return err
		}
		var open *schedule.Occurrence
		if stored != nil {
			open = &schedule.Occurrence{Due: stored.Due}
		}
		if fields.Policy == 0 {
			fields.Policy = old.Policy
		}
		fields.Policy = policyFor(fields.Schedule, fields.Policy)
		updated := old
		updated.Schedule, updated.Policy = fields.Schedule, fields.Policy
		res, err := schedule.Edit(engineTask(old), open, engineTask(updated), today)
		if err != nil {
			return err
		}
		if open == nil && res.Open != nil {
			// Something opens where nothing was open: the household gets
			// one more open task.
			if err := s.checkRoom(ctx); err != nil {
				return err
			}
		}
		task.Task, err = s.Tasks.Update(ctx, taskID, fields, now)
		if err != nil {
			return taskReference(err)
		}
		member := id.MemberID
		if task.Places, err = s.putAt(ctx, taskID, places, member, now); err != nil {
			return err
		}
		if task.Items, err = s.nameItems(ctx, taskID, items, member, now); err != nil {
			return err
		}
		if err := s.setSteps(ctx, taskID, steps, member, now); err != nil {
			return err
		}
		next, err := s.record(ctx, taskID, stored, res, now, &member)
		if err != nil {
			return err
		}
		if next != nil {
			if stored == nil || next.ID != stored.ID {
				opened = next.ID
			}
			if opened != uuid.Nil && replacedByEdit(res) {
				// The same work, on another day: what was ticked stays ticked.
				if err := s.Occurrences.CopyTicks(ctx, stored.ID, next.ID); err != nil {
					return err
				}
			}
			task.Open, task.ShowsOnNowFrom = next.ID, showsOnNowFrom(task.Task, &schedule.Occurrence{Due: next.Due}, today)
		}
		// Read now: the ticks are those of the occurrence that is open after all this.
		task.Steps, err = s.Tasks.StepsOf(ctx, taskID)
		return err
	})
	if err != nil {
		return SavedTask{}, err
	}
	if rolled {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelDebug, "task brought up to date", slog.String(observability.KeyTaskID, taskID.String()))
	}
	attrs := []slog.Attr{slog.String(observability.KeyTaskID, task.ID.String())}
	if opened != uuid.Nil {
		attrs = append(attrs, slog.String(observability.KeyOccurrenceID, opened.String()))
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "task updated", attrs...)
	s.publish(ctx)
	return task, nil
}

// Following is the occurrence that a completion or a discard set: the zero
// value when nothing follows.
type Following struct {
	ID   uuid.UUID
	Date schedule.Date
}

// Complete marks an open occurrence done, today, by the member. For a task
// that repeats it opens the next occurrence in the same transaction and
// returns it (after completion: one interval after today; on the calendar:
// the following date); the zero value when nothing follows (a one-off task, or a series whose next date would
// fall after its end date). An occurrence that is not the household's is
// ErrOccurrenceNotFound; one that is not open (any more) is
// ErrOccurrenceNotOpen. A member removed while the request was on its way
// is auth.ErrNotSignedIn, as for every change here. It never changes how
// many tasks have an open occurrence upward, so it takes only the task's
// row and never meets the ceiling.
func (s *TaskService) Complete(ctx context.Context, occurrenceID uuid.UUID) (Following, error) {
	return s.act(ctx, occurrenceID, schedule.Done)
}

// Discard takes an open occurrence off Now without doing it, as Complete,
// and sets the next occurrence of a repeating task the same way.
func (s *TaskService) Discard(ctx context.Context, occurrenceID uuid.UUID) (Following, error) {
	return s.act(ctx, occurrenceID, schedule.Discarded)
}

func (s *TaskService) act(ctx context.Context, occurrenceID uuid.UUID, how schedule.State) (Following, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return Following{}, errNotSignedIn
	}
	if err := s.allow(ctx, id.MemberID); err != nil {
		return Following{}, err
	}
	nextID, err := uuid.NewV7()
	if err != nil {
		return Following{}, fmt.Errorf("occurrence id: %w", err)
	}
	var taskID uuid.UUID
	var next Following
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		task, occ, err := s.lockOccurrence(ctx, occurrenceID)
		if errors.Is(err, errTaskDeleted) {
			return ErrOccurrenceNotFound
		}
		if err != nil {
			return err
		}
		if err := s.holdActor(ctx, id); err != nil {
			return err
		}
		taskID = task.ID
		if occ.State != schedule.Open {
			return ErrOccurrenceNotOpen
		}
		now := s.now()
		today, err := s.today(ctx, now)
		if err != nil {
			return err
		}
		res, err := schedule.Act(engineTask(task), &schedule.Occurrence{Due: occ.Due}, occ.Due, how, today)
		if errors.Is(err, schedule.ErrStale) {
			return ErrOccurrenceNotOpen
		}
		if err != nil {
			return err
		}
		for _, c := range res.Closed {
			member := id.MemberID
			err := s.Occurrences.Close(ctx, occ.ID, store.Action{State: c.State, On: c.On, By: &member, At: now})
			if errors.Is(err, store.ErrOccurrenceNotOpen) {
				return ErrOccurrenceNotOpen
			}
			if err != nil {
				return err
			}
		}
		// A repeating task's next occurrence; none for a one-off, nor past
		// the end date. It replaces the one just closed, so the count of
		// open tasks is unchanged. It records the occurrence it follows, by
		// which an undo of this action takes it back.
		if res.Open != nil {
			if _, err := s.Occurrences.OpenNext(ctx, nextID, task.ID, occ.ID, res.Open.Due, now); err != nil {
				return err
			}
			next = Following{ID: nextID, Date: res.Open.Due}
		}
		return nil
	})
	if err != nil {
		return Following{}, err
	}
	attrs := []slog.Attr{slog.String(observability.KeyOccurrenceID, occurrenceID.String()), slog.String(observability.KeyTaskID, taskID.String())}
	if next != (Following{}) {
		attrs = append(attrs, slog.String(observability.KeyNextOccurrenceID, next.ID.String()))
	}
	if how == schedule.Discarded {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "occurrence discarded", attrs...)
	} else {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "occurrence completed", attrs...)
	}
	s.publish(ctx)
	return next, nil
}

// replacedByEdit reports whether the edit put another occurrence in the place
// of the stored one. One that ended because its day had passed, as when the
// edit makes the task auto-discard, is not replaced: what follows it is new.
func replacedByEdit(res schedule.Result) bool {
	return slices.ContainsFunc(res.Closed, func(c schedule.Closed) bool {
		return c.Existing && c.State == schedule.Superseded
	})
}

// SetStepTicked ticks a step of a task for its open occurrence, or takes the
// tick away; as it is already, nothing changes (nil error). Ticks change
// nothing else: the last one does not complete the occurrence, and it can be
// completed with none. An occurrence that is not the household's, and a step
// that is not a current one of the same task, are ErrOccurrenceNotFound; an
// occurrence that is not open (any more), or whose day has ended it before the
// roll-forward recorded that, is ErrOccurrenceNotOpen.
func (s *TaskService) SetStepTicked(ctx context.Context, occurrenceID, stepID uuid.UUID, ticked bool) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	if err := s.allow(ctx, id.MemberID); err != nil {
		return err
	}
	var taskID uuid.UUID
	var changed bool
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		task, occ, err := s.lockOccurrence(ctx, occurrenceID)
		if errors.Is(err, errTaskDeleted) {
			return ErrOccurrenceNotFound
		}
		if err != nil {
			return err
		}
		if err := s.holdActor(ctx, id); err != nil {
			return err
		}
		taskID = task.ID
		if occ.State != schedule.Open {
			return ErrOccurrenceNotOpen
		}
		now := s.now()
		today, err := s.today(ctx, now)
		if err != nil {
			return err
		}
		if isDue(task, occ.Due, today) {
			return ErrOccurrenceNotOpen
		}
		steps, err := s.Tasks.StepsOf(ctx, taskID)
		if err != nil {
			return err
		}
		at := slices.IndexFunc(steps, func(step store.TaskStep) bool { return step.ID == stepID })
		if at < 0 {
			return ErrOccurrenceNotFound
		}
		if steps[at].Ticked == ticked {
			return nil
		}
		changed = true
		return s.Occurrences.SetTicked(ctx, occ, stepID, ticked, now)
	})
	if err != nil || !changed {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "step of a task ticked or unticked",
		slog.String(observability.KeyOccurrenceID, occurrenceID.String()), slog.String(observability.KeyTaskID, taskID.String()))
	s.publish(ctx)
	return nil
}

// Undo brings a done or discarded occurrence back to open and clears its
// recorded action, with the ticks its steps had, when the action is at most UndoWindow old and its task
// has been neither paused nor deleted since. When that
// action set a next occurrence (a task that repeats after completion), the
// undo takes it back too, in the same transaction: it is deleted outright,
// and accepted only while it is still open (not completed, discarded or
// superseded meanwhile). Otherwise the occurrence must be the task's latest
// and the task must have no open occurrence.
//
// The ceiling: taking back the next occurrence and reopening this one leaves
// the count of open tasks unchanged, so that undo is never refused for it.
// An undo with no next occurrence to take back adds an open task and needs
// the household to have fewer than MaxOpenTasks.
//
// Any member may do it. Otherwise it is ErrCannotUndo, whatever the reason;
// an occurrence that is not the household's is ErrOccurrenceNotFound.
// Waiting too long for the household's lock is ErrTasksBusy.
func (s *TaskService) Undo(ctx context.Context, occurrenceID uuid.UUID) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	if err := s.allow(ctx, id.MemberID); err != nil {
		return err
	}
	var taskID, removed uuid.UUID
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		// The household's lock, then the task's row, as every change.
		if err := s.lock(ctx); err != nil {
			return err
		}
		task, occ, err := s.lockOccurrence(ctx, occurrenceID)
		if errors.Is(err, errTaskDeleted) {
			return ErrCannotUndo // deleted since the action
		}
		if err != nil {
			return err
		}
		if err := s.holdActor(ctx, id); err != nil {
			return err
		}
		taskID = task.ID
		if occ.State != schedule.Done && occ.State != schedule.Discarded {
			return ErrCannotUndo
		}
		if task.Paused {
			// Paused since the action: nothing of it may be open, and the
			// next occurrence the action set, if any, was closed by the
			// pause.
			return ErrCannotUndo
		}
		now := s.now()
		if now.Sub(occ.ActedAt) > s.UndoWindow {
			return ErrCannotUndo
		}
		today, err := s.today(ctx, now)
		if err != nil {
			return err
		}
		// The next occurrence the action set, if it set one.
		var next *store.Occurrence
		switch n, err := s.Occurrences.Following(ctx, occ.ID); {
		case err == nil:
			if n.State != schedule.Open {
				return ErrCannotUndo // done, discarded or superseded since
			}
			if isDue(task, n.Due, today) {
				// The day has turned on it: it has expired or been replaced,
				// even if nothing has recorded it yet.
				return ErrCannotUndo
			}
			next = &n
		case !errors.Is(err, store.ErrNotFound):
			return err
		}
		// What must come after the occurrence: its next one, or nothing.
		// "Latest" is ordered by created_at, stamped from this service's
		// clock: it relies on that clock not stepping back within the time
		// three actions on one task take.
		latest, err := s.Occurrences.Latest(ctx, task.ID)
		if err != nil {
			return err
		}
		want := occ.ID
		if next != nil {
			want = next.ID
		}
		if latest.ID != want {
			return ErrCannotUndo
		}
		switch open, err := s.Occurrences.GetOpen(ctx, task.ID); {
		case err == nil:
			if next == nil || open.ID != next.ID {
				return ErrCannotUndo
			}
		case !errors.Is(err, store.ErrNotFound):
			return err
		case next != nil:
			return ErrCannotUndo
		}
		if next == nil {
			// Bringing it back adds an open task, so the ceiling holds for
			// it too: the place the action freed may have been taken
			// meanwhile.
			if err := s.checkRoom(ctx); errors.Is(err, ErrTooManyTasks) {
				return ErrCannotUndo
			} else if err != nil {
				return err
			}
		} else {
			// Taken back first: a task has one open occurrence at most.
			err := s.Occurrences.DeleteNext(ctx, next.ID)
			if errors.Is(err, store.ErrOccurrenceNotOpen) {
				return ErrCannotUndo
			}
			if err != nil {
				return err
			}
			removed = next.ID
		}
		err = s.Occurrences.Reopen(ctx, occ.ID)
		if errors.Is(err, store.ErrOccurrenceNotOpen) || errors.Is(err, store.ErrOpenOccurrenceExists) {
			return ErrCannotUndo
		}
		if err != nil {
			return err
		}
		// Back as it was. If the day has turned since the action (an undo
		// just after midnight), it is then brought up to date like any
		// other task: an auto-discard occurrence of yesterday expires, a
		// calendar occurrence a newer date has reached is replaced.
		reopened := occ
		reopened.State, reopened.ActedOn, reopened.ActedBy, reopened.ActedAt = schedule.Open, schedule.Date{}, nil, time.Time{}
		_, _, err = s.rollTask(ctx, task, &reopened, today, now)
		return err
	})
	if err != nil {
		return err
	}
	attrs := []slog.Attr{slog.String(observability.KeyOccurrenceID, occurrenceID.String()), slog.String(observability.KeyTaskID, taskID.String())}
	if removed != uuid.Nil {
		attrs = append(attrs, slog.String(observability.KeyNextOccurrenceID, removed.String()))
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "occurrence reopened", attrs...)
	s.publish(ctx)
	return nil
}

// errTaskDeleted: the occurrence's task was deleted. Completing or
// discarding answers as for an occurrence that does not exist, and undoing
// as for one that cannot be brought back.
var errTaskDeleted = errors.New("the occurrence's task was deleted")

// lockOccurrence returns the occurrence and its task, holding the task's
// row: what it returns stays true until the transaction ends, since every
// change to a task's occurrences takes the same lock. The occurrence is read
// again once the lock is held, so a change committed meanwhile is seen. An
// occurrence of a deleted task is errTaskDeleted.
func (s *TaskService) lockOccurrence(ctx context.Context, occurrenceID uuid.UUID) (store.Task, store.Occurrence, error) {
	occ, err := s.Occurrences.Get(ctx, occurrenceID)
	if errors.Is(err, store.ErrNotFound) {
		return store.Task{}, store.Occurrence{}, ErrOccurrenceNotFound
	}
	if err != nil {
		return store.Task{}, store.Occurrence{}, err
	}
	task, err := s.Tasks.GetForUpdate(ctx, occ.TaskID)
	if errors.Is(err, store.ErrNotFound) {
		// The task was deleted (no method returns a deleted task): its
		// occurrences are gone with it.
		return store.Task{}, store.Occurrence{}, errTaskDeleted
	}
	if err != nil {
		return store.Task{}, store.Occurrence{}, err
	}
	// Read again under the lock. An undo may have taken it back meanwhile
	// (a repeating task's next occurrence is deleted): then it is gone.
	occ, err = s.Occurrences.Get(ctx, occurrenceID)
	if errors.Is(err, store.ErrNotFound) {
		return store.Task{}, store.Occurrence{}, ErrOccurrenceNotFound
	}
	if err != nil {
		return store.Task{}, store.Occurrence{}, err
	}
	return task, occ, nil
}

// holdActor holds the acting member's row until the transaction ends,
// after the household's lock and the task's row (the one order every change
// takes its locks in, which a member's removal follows too). A member removed
// while the request was on its way is no longer signed in
// (auth.ErrNotSignedIn), and nothing is written: without the hold, an
// occurrence closed in their name would meet the foreign key once the
// removal commits.
func (s *TaskService) holdActor(ctx context.Context, id auth.Identity) error {
	err := s.Members.Hold(ctx, id.MemberID)
	if errors.Is(err, store.ErrNotFound) {
		return auth.ErrNotSignedIn
	}
	return err
}

// MemberHold holds a member's row before a write that names them
// (store.MemberRepository's Hold).
type MemberHold interface {
	Hold(ctx context.Context, id uuid.UUID) error
}

// lock takes the household's lock on its tasks, held until the
// transaction ends. Every change that can add an open task takes it first,
// before the task's row, so that the count checkRoom makes stays true until
// the change is written, and so that locks are always taken in one order:
// the household's lock, then a task's row, then the row of a member it
// names, then those of the places it names, then its links to them, then the
// same for the items it names.
// Deleting a place takes the same lock before the place's row.
// Complete and discard never add an open task (a repeating task's next
// occurrence replaces the one closed) and take only the task's row.
func (s *TaskService) lock(ctx context.Context) error {
	err := s.Tasks.Lock(ctx)
	if errors.Is(err, store.ErrTasksBusy) {
		return ErrTasksBusy
	}
	return err
}

// checkRoom refuses one more open task when the household has MaxOpenTasks
// already. It needs the household's lock (lock).
func (s *TaskService) checkRoom(ctx context.Context) error {
	n, err := s.Tasks.CountOpen(ctx)
	if err != nil {
		return err
	}
	if n >= MaxOpenTasks {
		return ErrTooManyTasks
	}
	return nil
}

// allow takes one write from the member's bucket.
func (s *TaskService) allow(ctx context.Context, member uuid.UUID) error {
	if s.Limiter == nil {
		return nil
	}
	if ok, retry := s.Limiter.Allow(ctx, member); !ok {
		return &TooManyError{Limit: LimitTaskWrites, RetryAfter: retry}
	}
	return nil
}

// today is the household's day at now, inside the transaction.
func (s *TaskService) today(ctx context.Context, now time.Time) (schedule.Date, error) {
	h, err := s.Households.Get(ctx)
	if err != nil {
		return schedule.Date{}, err
	}
	return householdToday(h, now)
}

// now is the service's clock, to the microsecond: the precision the
// database keeps.
func (s *TaskService) now() time.Time { return s.Now().Truncate(time.Microsecond) }

// publish tells every open screen of the household, the one that made the
// change included, that the tasks changed, after the change is committed.
// It carries nothing: a screen reads Now again.
func (s *TaskService) publish(ctx context.Context) {
	if s.Events != nil {
		s.Events.Publish(ctx, events.ToHousehold(), events.Message{Type: events.TypeTasksChanged})
	}
}

// engineTask is what the scheduling engine needs of a task.
func engineTask(t store.Task) schedule.Task {
	return schedule.Task{Schedule: t.Schedule, Policy: t.Policy, Paused: t.Paused}
}

// cleanTaskPlaces is the places sent, in their order, with each repeated id
// kept where it is first; nil when none were sent. More than MaxTaskPlaces is
// ErrTooManyTaskPlaces.
func cleanTaskPlaces(sent *[]uuid.UUID) (*[]uuid.UUID, error) {
	if sent == nil {
		return nil, nil
	}
	places := make([]uuid.UUID, 0, len(*sent))
	for _, id := range *sent {
		if !slices.Contains(places, id) {
			places = append(places, id)
		}
	}
	if len(places) > MaxTaskPlaces {
		return nil, ErrTooManyTaskPlaces
	}
	return &places, nil
}

// putAt puts the task at places, or leaves it at those it is at when places is
// nil, and returns them. A place is any current one of the household except
// Home (ErrTaskPlaceNotFound otherwise). The caller holds the tasks lock,
// which deleting a place takes too, and the rows of the task and the member.
func (s *TaskService) putAt(ctx context.Context, task uuid.UUID, places *[]uuid.UUID, member uuid.UUID, now time.Time) ([]store.TaskPlace, error) {
	if places != nil {
		err := s.Tasks.SetPlaces(ctx, task, *places, member, now)
		if errors.Is(err, store.ErrTaskPlaceNotFound) {
			return nil, ErrTaskPlaceNotFound
		}
		if err != nil {
			return nil, err
		}
	}
	return s.Tasks.PlacesOf(ctx, task)
}

// StepTextError is a step whose text is refused: the one at Index of those
// sent, for Reason (ErrStepBlank, ErrStepTooLong or ErrStepUnusable).
type StepTextError struct {
	Index  int
	Reason error
}

func (e *StepTextError) Error() string { return fmt.Sprintf("step %d: %v", e.Index, e.Reason) }
func (e *StepTextError) Unwrap() error { return e.Reason }

// Why the text of a step is refused (StepTextError).
var (
	ErrStepBlank    = errors.New("the text is empty once trimmed, or shows no visible character")
	ErrStepTooLong  = errors.New("the text is longer than 120 characters")
	ErrStepUnusable = errors.New("the text holds control, separator or invisible formatting characters")
)

// cleanTaskSteps is the steps sent, in their order, with their texts cleaned as
// a title is; nil when none were sent. More than MaxTaskSteps is
// ErrTooManyTaskSteps, and a text that breaks the rules a *StepTextError.
func cleanTaskSteps(sent *[]StepInput) (*[]StepInput, error) {
	if sent == nil {
		return nil, nil
	}
	if len(*sent) > MaxTaskSteps {
		return nil, ErrTooManyTaskSteps
	}
	steps := slices.Clone(*sent)
	for i := range steps {
		text, problem := cleanLine(steps[i].Text, maxStepChars)
		switch problem {
		case lineBlank:
			return nil, &StepTextError{Index: i, Reason: ErrStepBlank}
		case lineTooLong:
			return nil, &StepTextError{Index: i, Reason: ErrStepTooLong}
		case lineUnusable:
			return nil, &StepTextError{Index: i, Reason: ErrStepUnusable}
		}
		steps[i].Text = text
	}
	return &steps, nil
}

// setSteps makes steps those of the task, or leaves those it has when steps is
// nil. The caller holds the rows of the task and the member.
func (s *TaskService) setSteps(ctx context.Context, task uuid.UUID, steps *[]StepInput, member uuid.UUID, now time.Time) error {
	if steps == nil {
		return nil
	}
	has, err := s.Tasks.StepsOf(ctx, task)
	if err != nil {
		return err
	}
	kept := make(map[uuid.UUID]bool, len(has)) // whether the step may still be claimed
	for _, step := range has {
		kept[step.ID] = true
	}
	put := make([]store.TaskStep, len(*steps))
	for i, step := range *steps {
		put[i].Text = step.Text
		if step.ID != nil && kept[*step.ID] {
			put[i].ID, kept[*step.ID] = *step.ID, false
			continue
		}
		if put[i].ID, err = uuid.NewV7(); err != nil {
			return fmt.Errorf("step id: %w", err)
		}
	}
	return s.Tasks.SetSteps(ctx, task, put, member, now)
}

// TaskItems reads the items a task names, in the caller's transaction.
type TaskItems interface {
	OfTask(ctx context.Context, task uuid.UUID) ([]LocatedItem, error)
}

// cleanTaskItems is the items sent with each repeated id given once; nil when
// none were sent. More than MaxTaskItems is ErrTooManyTaskItems.
func cleanTaskItems(sent *[]uuid.UUID) (*[]uuid.UUID, error) {
	if sent == nil {
		return nil, nil
	}
	items := slices.Clone(*sent)
	slices.SortFunc(items, func(a, b uuid.UUID) int { return slices.Compare(a[:], b[:]) })
	items = slices.Compact(items)
	if len(items) > MaxTaskItems {
		return nil, ErrTooManyTaskItems
	}
	return &items, nil
}

// nameItems makes items the ones the task names, or leaves those it has when
// items is nil, and returns them. The caller holds the tasks lock and the rows
// of the task, the member and the places.
func (s *TaskService) nameItems(ctx context.Context, task uuid.UUID, items *[]uuid.UUID, member uuid.UUID, now time.Time) ([]LocatedItem, error) {
	if items != nil {
		err := s.Tasks.SetItems(ctx, task, *items, member, now)
		if errors.Is(err, store.ErrTaskItemNotFound) {
			return nil, ErrTaskItemNotFound
		}
		if err != nil {
			return nil, err
		}
	}
	return s.itemsOf(ctx, task)
}

// itemsOf is the items the task names. The caller reads in one snapshot, or
// holds the tasks lock: deleting a place takes it too, so the place of an item
// read is still among the places read after it.
func (s *TaskService) itemsOf(ctx context.Context, task uuid.UUID) ([]LocatedItem, error) {
	if s.Items == nil {
		return nil, nil
	}
	return s.Items.OfTask(ctx, task)
}

// taskReference maps a member that is not there.
func taskReference(err error) error {
	if errors.Is(err, store.ErrMemberNotFound) {
		return ErrAssigneeNotFound
	}
	return err
}

// cleanTask checks a task's title and notes and returns its fields ready to
// store. The title follows the rule of place names (cleanLine), up to 120
// characters; the notes keep their line breaks (cleanLines), up to 2000
// characters, and blank notes are none. The time of day follows
// cleanTimeOfDay. The engine checks the schedule and the miss policy (a zero
// Policy is left for the caller to fill).
func cleanTask(in TaskInput) (store.TaskFields, error) {
	title, problem := cleanLine(in.Title, maxTitleChars)
	switch problem {
	case lineBlank:
		return store.TaskFields{}, ErrTitleBlank
	case lineTooLong:
		return store.TaskFields{}, ErrTitleTooLong
	case lineUnusable:
		return store.TaskFields{}, ErrTitleUnusable
	}
	notes, problem := cleanLines(in.Notes, maxNotesChars)
	switch problem {
	case lineTooLong:
		return store.TaskFields{}, ErrNotesTooLong
	case lineUnusable, lineBlank:
		return store.TaskFields{}, ErrNotesUnusable
	}
	at, err := cleanTimeOfDay(in.TimeOfDay, in.Schedule)
	if err != nil {
		return store.TaskFields{}, err
	}
	return store.TaskFields{
		Title: title, Notes: notes, Schedule: in.Schedule, Policy: in.Policy, TimeOfDay: at,
		AssigneeID: in.AssigneeID,
	}, nil
}

// cleanTimeOfDay reads a task's time of day as sent (HH:MM; nil for none)
// for a task with schedule sch. One that is not a time is
// ErrInvalidTimeOfDay; one given to a one-off task with no date, which has
// no day to put it in, is ErrTimeOfDayUndated. Any other task may have one,
// whatever the time is now: it is an indication, never checked against the
// clock.
func cleanTimeOfDay(raw *string, sch schedule.Schedule) (schedule.TimeOfDay, error) {
	if raw == nil {
		return schedule.TimeOfDay{}, nil
	}
	at, err := schedule.ParseTimeOfDay(*raw)
	if err != nil {
		return schedule.TimeOfDay{}, ErrInvalidTimeOfDay
	}
	if sch.Kind == schedule.OneOffKind && sch.OneOff.Mode == schedule.NoDate {
		return schedule.TimeOfDay{}, ErrTimeOfDayUndated
	}
	return at, nil
}

// MemberService lists the members of the signed-in member's household.
type MemberService struct {
	Members store.MemberRepository
	TwoStep store.TwoStepRepository
	Tx      Transactor
}

// ListedMember is a member as the household sees them.
type ListedMember struct {
	store.Member
	// TwoStep says that they have two-step sign-in on. An agent is not told.
	TwoStep bool
}

// List returns the household's members, the oldest first.
func (s *MemberService) List(ctx context.Context) ([]ListedMember, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return nil, errNotSignedIn
	}
	var out []ListedMember
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		members, err := s.Members.List(ctx)
		if err != nil {
			return err
		}
		var on []uuid.UUID
		if id.Agent == nil {
			if on, err = s.TwoStep.ListOn(ctx); err != nil {
				return err
			}
		}
		out = make([]ListedMember, len(members))
		for i, m := range members {
			out[i] = ListedMember{Member: m, TwoStep: slices.Contains(on, m.ID)}
		}
		return nil
	})
	return out, err
}
