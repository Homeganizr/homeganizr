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
	ErrAssigneeNotFound   = errors.New("the task's member is not a member of the household")
	ErrTaskRoomNotFound   = errors.New("the task's room is not a room of the household")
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
	// DefaultUndoWindow is how long after it was completed or discarded an
	// occurrence can be brought back: the 6 seconds the app shows, and room
	// for a slow connection.
	DefaultUndoWindow = 10 * time.Second
	// maxTitleChars is the longest task title, in characters.
	maxTitleChars = 120
	// maxNotesChars is the longest task notes, in characters.
	maxNotesChars = 2000
)

// TaskInput is a task's definition as a member gives it, to create a task
// or to replace one. Every field is given: an empty one means none, except
// Policy, whose zero value means the default of the schedule's kind.
type TaskInput struct {
	Title      string
	Notes      string
	Schedule   schedule.Schedule
	Policy     schedule.MissPolicy
	AssigneeID *uuid.UUID
	RoomID     *uuid.UUID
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
	// Tx scopes the work to the context's tenant (the household transactor).
	Tx Transactor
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
}

// GetNow returns the household's open occurrences in the sections of Now.
// An occurrence dated later than today is in none of them.
func (s *TaskService) GetNow(ctx context.Context) (Now, error) {
	if _, ok := auth.From(ctx); !ok {
		return Now{}, errNotSignedIn
	}
	var now Now
	var open []store.NowOccurrence
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		if now.Today, err = s.today(ctx, s.now()); err != nil {
			return err
		}
		open, err = s.Occurrences.ListOpen(ctx)
		return err
	})
	if err != nil {
		return Now{}, err
	}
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
	// Today: in the order the tasks were created. Still open: the earliest
	// date first. Any time: deadlines first, the nearest first, then no
	// date, the oldest first. Ties go to the older task.
	slices.SortFunc(now.DueToday, byCreation)
	slices.SortFunc(now.StillOpen, func(a, b store.NowOccurrence) int {
		return cmp.Or(a.Due.Compare(b.Due), byCreation(a, b))
	})
	slices.SortFunc(now.AnyTime, func(a, b store.NowOccurrence) int {
		switch {
		case a.Due.IsZero() != b.Due.IsZero():
			if a.Due.IsZero() {
				return 1
			}
			return -1
		case !a.Due.IsZero():
			return cmp.Or(a.Due.Compare(b.Due), byCreation(a, b))
		}
		return byCreation(a, b)
	})
	return now, nil
}

// byCreation orders by when the task was created, then by id (version 7
// ids follow creation too).
func byCreation(a, b store.NowOccurrence) int {
	return cmp.Or(a.Task.CreatedAt.Compare(b.Task.CreatedAt), slices.Compare(a.Task.ID[:], b.Task.ID[:]))
}

// Get returns a task. A task that is not the household's is ErrTaskNotFound.
func (s *TaskService) Get(ctx context.Context, id uuid.UUID) (store.Task, error) {
	if _, ok := auth.From(ctx); !ok {
		return store.Task{}, errNotSignedIn
	}
	var task store.Task
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		task, err = s.Tasks.Get(ctx, id)
		if errors.Is(err, store.ErrNotFound) {
			return ErrTaskNotFound
		}
		return err
	})
	return task, err
}

// Create creates a task and its open occurrence. It refuses a title or
// notes that break their rules (ErrTitle*, ErrNotes*), a schedule the engine
// refuses on today (*schedule.ValidationError: a date before today), a
// member or room that is not the household's (ErrAssigneeNotFound,
// ErrTaskRoomNotFound), and a household that has MaxOpenTasks open tasks
// already (ErrTooManyTasks).
func (s *TaskService) Create(ctx context.Context, in TaskInput) (store.Task, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.Task{}, errNotSignedIn
	}
	if err := s.allow(id.MemberID); err != nil {
		return store.Task{}, err
	}
	fields, err := cleanTask(in)
	if err != nil {
		return store.Task{}, err
	}
	taskID, err := uuid.NewV7()
	if err != nil {
		return store.Task{}, fmt.Errorf("task id: %w", err)
	}
	occurrenceID, err := uuid.NewV7()
	if err != nil {
		return store.Task{}, fmt.Errorf("occurrence id: %w", err)
	}
	var task store.Task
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
		res, err := schedule.Create(engineTask(store.Task{Schedule: fields.Schedule}), today)
		if err != nil {
			return err
		}
		if err := s.checkRoom(ctx); err != nil {
			return err
		}
		task, err = s.Tasks.Create(ctx, taskID, fields, now)
		if err != nil {
			return taskReference(err)
		}
		if res.Open == nil { // Create always opens one
			return errNothingOpened
		}
		_, err = s.Occurrences.Open(ctx, occurrenceID, task.ID, res.Open.Due, now)
		return err
	})
	if err != nil {
		return store.Task{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "task created",
		slog.String(observability.KeyTaskID, task.ID.String()), slog.String(observability.KeyOccurrenceID, occurrenceID.String()))
	s.publish(ctx, id)
	return task, nil
}

// errNothingOpened: the engine started a task without an occurrence, which
// it never does.
var errNothingOpened = errors.New("the scheduling engine opened no occurrence for a new task")

// errUnstoredClosure: the engine asked to record an occurrence that was
// never stored, which no schedule a task can have yet does (only a miss
// policy of auto-discard, or a calendar rule, rolls through occurrences
// that were never stored).
var errUnstoredClosure = errors.New("the scheduling engine closed an occurrence that was never stored")

// Update replaces a task's definition. A schedule equal to the stored one
// is not checked again and leaves the occurrence alone. A different one
// follows Create's date rule; the open occurrence, if any, is closed as
// superseded on today by the member, and a new one opens. Opening one where
// none was open counts against MaxOpenTasks. A task that is not the
// household's is ErrTaskNotFound; the other refusals are Create's.
func (s *TaskService) Update(ctx context.Context, taskID uuid.UUID, in TaskInput) (store.Task, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.Task{}, errNotSignedIn
	}
	if err := s.allow(id.MemberID); err != nil {
		return store.Task{}, err
	}
	fields, err := cleanTask(in)
	if err != nil {
		return store.Task{}, err
	}
	newID, err := uuid.NewV7()
	if err != nil {
		return store.Task{}, fmt.Errorf("occurrence id: %w", err)
	}
	var task store.Task
	var opened uuid.UUID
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
		var open *schedule.Occurrence
		stored, err := s.Occurrences.GetOpen(ctx, taskID)
		switch {
		case err == nil:
			open = &schedule.Occurrence{Due: stored.Due}
		case !errors.Is(err, store.ErrNotFound):
			return err
		}
		updated := old
		updated.Schedule = fields.Schedule
		res, err := schedule.Edit(engineTask(old), open, engineTask(updated), today)
		if err != nil {
			return err
		}
		closedStored := false
		for _, c := range res.Closed {
			if !c.Existing {
				return errUnstoredClosure
			}
			closedStored = true
		}
		replace := res.Open != nil && (open == nil || closedStored)
		if replace && open == nil {
			// Something opens where nothing was open: the household gets
			// one more open task.
			if err := s.checkRoom(ctx); err != nil {
				return err
			}
		}
		task, err = s.Tasks.Update(ctx, taskID, fields, now)
		if err != nil {
			return taskReference(err)
		}
		for _, c := range res.Closed {
			member := id.MemberID
			if err := s.Occurrences.Close(ctx, stored.ID, store.Action{State: c.State, On: c.On, By: &member, At: now}); err != nil {
				return err
			}
		}
		if replace {
			if _, err := s.Occurrences.Open(ctx, newID, taskID, res.Open.Due, now); err != nil {
				return err
			}
			opened = newID
		}
		return nil
	})
	if err != nil {
		return store.Task{}, err
	}
	attrs := []slog.Attr{slog.String(observability.KeyTaskID, task.ID.String())}
	if opened != uuid.Nil {
		attrs = append(attrs, slog.String(observability.KeyOccurrenceID, opened.String()))
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "task updated", attrs...)
	s.publish(ctx, id)
	return task, nil
}

// Complete marks an open occurrence done, today, by the member. For a task
// that repeats after completion it opens the next occurrence in the same
// transaction, one interval after today, and returns its date; the zero date
// when nothing follows (a one-off task, or a series whose next date would
// fall after its end date). An occurrence that is not the household's is
// ErrOccurrenceNotFound; one that is not open (any more) is
// ErrOccurrenceNotOpen. A member removed while the request was on its way
// is auth.ErrNotSignedIn, as for every change here. It never changes how
// many tasks have an open occurrence upward, so it takes only the task's
// row and never meets the ceiling.
func (s *TaskService) Complete(ctx context.Context, occurrenceID uuid.UUID) (schedule.Date, error) {
	return s.act(ctx, occurrenceID, schedule.Done)
}

// Discard takes an open occurrence off Now without doing it, as Complete,
// and sets the next occurrence of a repeating task the same way.
func (s *TaskService) Discard(ctx context.Context, occurrenceID uuid.UUID) (schedule.Date, error) {
	return s.act(ctx, occurrenceID, schedule.Discarded)
}

func (s *TaskService) act(ctx context.Context, occurrenceID uuid.UUID, how schedule.State) (schedule.Date, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return schedule.Date{}, errNotSignedIn
	}
	if err := s.allow(id.MemberID); err != nil {
		return schedule.Date{}, err
	}
	nextID, err := uuid.NewV7()
	if err != nil {
		return schedule.Date{}, fmt.Errorf("occurrence id: %w", err)
	}
	var taskID uuid.UUID
	var next schedule.Date
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		task, occ, err := s.lockOccurrence(ctx, occurrenceID)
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
			next = res.Open.Due
		}
		return nil
	})
	if err != nil {
		return schedule.Date{}, err
	}
	attrs := []slog.Attr{slog.String(observability.KeyOccurrenceID, occurrenceID.String()), slog.String(observability.KeyTaskID, taskID.String())}
	if !next.IsZero() {
		attrs = append(attrs, slog.String(observability.KeyNextOccurrenceID, nextID.String()))
	}
	if how == schedule.Discarded {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "occurrence discarded", attrs...)
	} else {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "occurrence completed", attrs...)
	}
	s.publish(ctx, id)
	return next, nil
}

// Undo brings a done or discarded occurrence back to open and clears its
// recorded action, when the action is at most UndoWindow old. When that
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
	if err := s.allow(id.MemberID); err != nil {
		return err
	}
	var taskID, removed uuid.UUID
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		// The household's lock, then the task's row, as every change.
		if err := s.lock(ctx); err != nil {
			return err
		}
		task, occ, err := s.lockOccurrence(ctx, occurrenceID)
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
		if s.now().Sub(occ.ActedAt) > s.UndoWindow {
			return ErrCannotUndo
		}
		// The next occurrence the action set, if it set one.
		var next *store.Occurrence
		switch n, err := s.Occurrences.Following(ctx, occ.ID); {
		case err == nil:
			if n.State != schedule.Open {
				return ErrCannotUndo // done, discarded or superseded since
			}
			next = &n
		case !errors.Is(err, store.ErrNotFound):
			return err
		}
		// What must come after the occurrence: its next one, or nothing.
		// "Latest" is ordered by created_at, stamped from this service's
		// clock: it relies on the clocks of the instances agreeing (and not
		// stepping back) within the time three actions on one task take.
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
	s.publish(ctx, id)
	return nil
}

// lockOccurrence returns the occurrence and its task, holding the task's
// row: what it returns stays true until the transaction ends, since every
// change to a task's occurrences takes the same lock. The occurrence is read
// again once the lock is held, so a change committed meanwhile is seen.
func (s *TaskService) lockOccurrence(ctx context.Context, occurrenceID uuid.UUID) (store.Task, store.Occurrence, error) {
	occ, err := s.Occurrences.Get(ctx, occurrenceID)
	if errors.Is(err, store.ErrNotFound) {
		return store.Task{}, store.Occurrence{}, ErrOccurrenceNotFound
	}
	if err != nil {
		return store.Task{}, store.Occurrence{}, err
	}
	task, err := s.Tasks.GetForUpdate(ctx, occ.TaskID)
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
// the household's lock, then a task's row, then the row of a room or member
// it names. Removing a room takes the same lock before the room's row.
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
func (s *TaskService) allow(member uuid.UUID) error {
	if s.Limiter == nil {
		return nil
	}
	if ok, retry := s.Limiter.Allow(member); !ok {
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
func (s *TaskService) publish(ctx context.Context, id auth.Identity) {
	if s.Events != nil {
		s.Events.Publish(ctx, events.ToHousehold(id.HouseholdID), events.Message{Type: events.TypeTasksChanged})
	}
}

// engineTask is what the scheduling engine needs of a task. The miss policy
// is the default for the kind: no task chooses another yet.
func engineTask(t store.Task) schedule.Task {
	return schedule.Task{Schedule: t.Schedule, Policy: schedule.DefaultMissPolicy(t.Schedule.Kind)}
}

// taskReference maps a member or room the household does not have.
func taskReference(err error) error {
	switch {
	case errors.Is(err, store.ErrMemberNotFound):
		return ErrAssigneeNotFound
	case errors.Is(err, store.ErrRoomNotFound):
		return ErrTaskRoomNotFound
	}
	return err
}

// cleanTask checks a task's title and notes and returns its fields ready to
// store. The title follows the rule of room names (cleanLine), up to 120
// characters; the notes keep their line breaks (cleanLines), up to 2000
// characters, and blank notes are none. The engine checks the schedule
// itself.
//
// For now a task's schedule is one-off or repeats after completion, and its
// miss policy is its kind's default: tasks that repeat on the calendar and
// another miss policy have no storage yet, so they are refused as an invalid
// schedule.
func cleanTask(in TaskInput) (store.TaskFields, error) {
	if in.Schedule.Kind == schedule.CalendarKind {
		return store.TaskFields{}, &schedule.ValidationError{Field: "kind", Reason: schedule.KindUnknown}
	}
	if in.Policy != 0 && in.Policy != schedule.DefaultMissPolicy(in.Schedule.Kind) {
		return store.TaskFields{}, &schedule.ValidationError{Field: "policy", Reason: schedule.PolicyUnknown}
	}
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
	return store.TaskFields{Title: title, Notes: notes, Schedule: in.Schedule, AssigneeID: in.AssigneeID, RoomID: in.RoomID}, nil
}

// MemberService lists the members of the signed-in member's household.
type MemberService struct {
	Members store.MemberRepository
	// Tx scopes the work to the context's tenant (the household transactor).
	Tx Transactor
}

// List returns the household's members, the oldest first.
func (s *MemberService) List(ctx context.Context) ([]store.Member, error) {
	if _, ok := auth.From(ctx); !ok {
		return nil, errNotSignedIn
	}
	var members []store.Member
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		members, err = s.Members.List(ctx)
		return err
	})
	return members, err
}
