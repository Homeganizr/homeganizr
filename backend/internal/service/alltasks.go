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
	"golang.org/x/text/collate"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why pausing, resuming or deleting a task is refused. The handler turns
// each into its answer.
var (
	ErrTaskNotRepeating = errors.New("only a repeating task can be paused or resumed")
	ErrTaskEnded        = errors.New("the task has ended: its end date has passed, or its rule has no date left")
	ErrTooManyPaused    = errors.New("the household already has the most paused tasks it can have")
)

// MaxPausedTasks is the most paused tasks a household can have.
const MaxPausedTasks = 1000

// Next says when a running task is next, as the list of tasks shows it.
type Next int

const (
	// NextToday: its open occurrence is on Now for today.
	NextToday Next = iota + 1
	// NextOnListNow: its open occurrence is on Now from an earlier day. No
	// date goes with it: the list says where the task is, not since when.
	NextOnListNow
	// NextDate: its open occurrence is dated after today.
	NextDate
	// NextDeadline: a one-off task whose deadline is after today.
	NextDeadline
	// NextAnyTime: a one-off task with no date.
	NextAnyTime
)

// TaskList is the household's tasks, as the All tasks screen shows them: its
// day, the tasks with something to do and the paused ones.
type TaskList struct {
	Today schedule.Date
	// Running are the tasks with an open occurrence, in the order of their
	// next date (see ListTasks).
	Running []RunningTask
	// Paused are the paused tasks, by title.
	Paused []store.ListedTask
}

// RunningTask is a task with something to do and when it is next. Date is
// the date that goes with Next: the open occurrence's date for NextDate and
// NextDeadline, zero otherwise.
type RunningTask struct {
	store.ListedTask
	Next Next
	Date schedule.Date
}

// ListTasks returns the household's tasks with something to do and its
// paused tasks, after the household is brought up to date on today, by the
// read GetNow and GetUpcoming share (and with the same ErrTasksBusy). Both
// lists are read in one snapshot (readOpen), so they are of the same moment:
// a task paused or resumed meanwhile is in exactly one of them. A task with nothing open that is not paused (a finished
// one-off, a series past its end date) is in neither list, and a deleted
// task never is.
//
// Running is in the order of the next date: the tasks on Now for today
// first, then those on Now from an earlier day, the earliest first, then the
// later dates in order with the deadlines among them at their date, then the
// tasks with no date, the oldest first; within one date, the order Now uses
// (dueOrder). Paused is by title, in the context's language, ignoring case
// and accents, then the oldest first.
func (s *TaskService) ListTasks(ctx context.Context) (TaskList, error) {
	if _, ok := auth.From(ctx); !ok {
		return TaskList{}, errNotSignedIn
	}
	var paused []store.ListedTask
	today, loc, open, err := s.readCurrent(ctx, func(ctx context.Context) error {
		var err error
		paused, err = s.Tasks.ListPaused(ctx)
		return err
	})
	if err != nil {
		return TaskList{}, err
	}
	sortByTitle(ctx, paused)
	return TaskList{Today: today, Running: runningTasks(open, today, loc), Paused: paused}, nil
}

// runningTasks is the tasks of open, the household's open occurrences on
// today, in the order of their next date (see ListTasks).
func runningTasks(open []store.NowOccurrence, today schedule.Date, loc *time.Location) []RunningTask {
	// Sorted with the open occurrence each task is next by.
	type ranked struct {
		r RunningTask
		o store.NowOccurrence
	}
	running := make([]ranked, 0, len(open))
	for _, o := range open {
		r := RunningTask{ListedTask: store.ListedTask{Task: o.Task, Assignee: o.Assignee}}
		switch schedule.NowSection(engineTask(o.Task), &schedule.Occurrence{Due: o.Due}, today) {
		case schedule.Today:
			r.Next = NextToday
		case schedule.StillOpen:
			r.Next = NextOnListNow
		case schedule.AnyTime:
			if o.Due.IsZero() {
				r.Next = NextAnyTime
			} else {
				r.Next, r.Date = NextDeadline, o.Due
			}
		case schedule.NotNow:
			r.Next, r.Date = NextDate, o.Due
		}
		running = append(running, ranked{r, o})
	}
	due := newDueOrder(loc)
	slices.SortFunc(running, func(a, b ranked) int {
		ga, gb := nextGroup(a.r.Next), nextGroup(b.r.Next)
		if ga != gb {
			return cmp.Compare(ga, gb)
		}
		if a.r.Next == NextAnyTime {
			return byCreation(a.o, b.o)
		}
		return due.compare(a.o, b.o)
	})
	out := make([]RunningTask, 0, len(running))
	for _, r := range running {
		out = append(out, r.r)
	}
	return out
}

// sortByTitle orders paused tasks by title, in the context's language,
// ignoring case and accents, then the oldest first.
func sortByTitle(ctx context.Context, paused []store.ListedTask) {
	byTitle := collate.New(i18n.Language(ctx), collate.IgnoreCase, collate.IgnoreDiacritics)
	slices.SortFunc(paused, func(a, b store.ListedTask) int {
		return cmp.Or(byTitle.CompareString(a.Task.Title, b.Task.Title),
			a.Task.CreatedAt.Compare(b.Task.CreatedAt), slices.Compare(a.Task.ID[:], b.Task.ID[:]))
	})
}

// MaxItemTasks is the most tasks an item is shown with.
const MaxItemTasks = 100

// ItemTask is a task that names an item, as the item's page shows it. Next and
// Date are RunningTask's, and zero for a paused task.
type ItemTask struct {
	ID     uuid.UUID
	Title  string
	Paused bool
	Next   Next
	Date   schedule.Date
}

// NamingItem returns the tasks that name the item, brought up to date on today
// first by the read ListTasks shares (and with the same ErrTasksBusy): those
// with something to do, then the paused ones, each in ListTasks' order, at
// most MaxItemTasks, and whether there are more. A task that has ended or was
// deleted is not among them. read runs in the snapshot that is answered, and
// again when a new one is taken; its error ends the call.
func (s *TaskService) NamingItem(ctx context.Context, item uuid.UUID, read func(ctx context.Context) error) (tasks []ItemTask, more bool, err error) {
	if _, ok := auth.From(ctx); !ok {
		return nil, false, errNotSignedIn
	}
	var naming []uuid.UUID
	var paused []store.ListedTask
	today, loc, open, err := s.readCurrent(ctx, func(ctx context.Context) error {
		if err := read(ctx); err != nil {
			return err
		}
		var err error
		if naming, err = s.Tasks.ListNaming(ctx, item); err != nil {
			return err
		}
		paused = nil
		if len(naming) > 0 {
			paused, err = s.Tasks.ListPaused(ctx)
		}
		return err
	})
	if err != nil {
		return nil, false, err
	}
	names := make(map[uuid.UUID]bool, len(naming))
	for _, id := range naming {
		names[id] = true
	}
	open = slices.DeleteFunc(open, func(o store.NowOccurrence) bool { return !names[o.Task.ID] })
	paused = slices.DeleteFunc(paused, func(t store.ListedTask) bool { return !names[t.Task.ID] })
	sortByTitle(ctx, paused)
	tasks = make([]ItemTask, 0, len(open)+len(paused))
	for _, r := range runningTasks(open, today, loc) {
		tasks = append(tasks, ItemTask{ID: r.Task.ID, Title: r.Task.Title, Next: r.Next, Date: r.Date})
	}
	for _, t := range paused {
		tasks = append(tasks, ItemTask{ID: t.Task.ID, Title: t.Task.Title, Paused: true})
	}
	return tasks[:min(len(tasks), MaxItemTasks)], len(tasks) > MaxItemTasks, nil
}

// nextGroup is where a running task's kind of next date puts it in the list:
// today, then on the list from earlier days, then the later dates and
// deadlines together, then no date.
func nextGroup(n Next) int {
	switch n {
	case NextToday:
		return 0
	case NextOnListNow:
		return 1
	case NextDate, NextDeadline:
		return 2
	}
	return 3
}

// Pause pauses a repeating task: the task is first brought up to date on
// today, as the roll-forward job would, then what is still open is closed
// silently, as discarded by the member on today (the engine's Pause), and
// nothing opens after it until it is resumed. A task already paused is left
// as it is (nil error). A task with nothing open once brought up to date has
// ended (its end date has passed, or its rule has no date left): it is
// ErrTaskEnded and nothing changes, so that a finished task, which no list
// shows, does not come back as a paused one. A one-off task is
// ErrTaskNotRepeating; a household with MaxPausedTasks paused tasks already
// is ErrTooManyPaused; a task that is not the household's, or deleted, is
// ErrTaskNotFound.
func (s *TaskService) Pause(ctx context.Context, taskID uuid.UUID) (SavedTask, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return SavedTask{}, errNotSignedIn
	}
	if err := s.allow(ctx, id.MemberID); err != nil {
		return SavedTask{}, err
	}
	var task SavedTask
	var closed uuid.UUID
	var changed bool
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		// The household's lock (the count of paused tasks is read under it),
		// then the task's row, then the member's: the one order.
		old, err := s.lockTask(ctx, taskID)
		if err != nil {
			return err
		}
		if err := s.holdActor(ctx, id); err != nil {
			return err
		}
		if !old.Schedule.Kind.Repeating() {
			return ErrTaskNotRepeating
		}
		if old.Paused {
			// Paused already: nothing changes. Read for the answer, which
			// shows the room.
			if task.Task, err = s.Tasks.Get(ctx, taskID); err != nil {
				return err
			}
			task.Items, err = s.itemsOf(ctx, taskID)
			return err
		}
		n, err := s.Tasks.CountPaused(ctx)
		if err != nil {
			return err
		}
		if n >= MaxPausedTasks {
			return ErrTooManyPaused
		}
		now := s.now()
		today, err := s.today(ctx, now)
		if err != nil {
			return err
		}
		closed, err = s.closeSilently(ctx, old, today, now, id.MemberID, schedule.Pause)
		if errors.Is(err, schedule.ErrEnded) {
			// Rolled back with the rest: what bringing it up to date wrote is
			// written again by the next read or walk.
			return ErrTaskEnded
		}
		if err != nil {
			return err
		}
		if task.Task, err = s.Tasks.Pause(ctx, taskID, now); err != nil {
			return err
		}
		changed = true
		task.Items, err = s.itemsOf(ctx, taskID)
		return err
	})
	if err != nil {
		return SavedTask{}, err
	}
	if changed {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "task paused", changeAttrs(taskID, closed)...)
		s.publish(ctx)
	}
	return task, nil
}

// Resume resumes a paused task (the engine's Resume): a calendar task on the
// first date of its rule on or after both today and its counted-from date, a
// task that repeats after completion due today. A task that is not paused is
// left as it is (nil error). A task that has ended (its end date has passed,
// or its rule has no date left before it) is ErrTaskEnded, and stays paused.
// It adds a task with something to do, so it is refused at MaxOpenTasks
// (ErrTooManyTasks). A one-off task is ErrTaskNotRepeating; a task that is
// not the household's, or deleted, is ErrTaskNotFound.
func (s *TaskService) Resume(ctx context.Context, taskID uuid.UUID) (SavedTask, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return SavedTask{}, errNotSignedIn
	}
	if err := s.allow(ctx, id.MemberID); err != nil {
		return SavedTask{}, err
	}
	occurrenceID, err := uuid.NewV7()
	if err != nil {
		return SavedTask{}, fmt.Errorf("occurrence id: %w", err)
	}
	var task SavedTask
	var changed bool
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		old, err := s.lockTask(ctx, taskID)
		if err != nil {
			return err
		}
		if err := s.holdActor(ctx, id); err != nil {
			return err
		}
		if !old.Schedule.Kind.Repeating() {
			return ErrTaskNotRepeating
		}
		now := s.now()
		today, err := s.today(ctx, now)
		if err != nil {
			return err
		}
		if !old.Paused {
			// Running already: nothing changes; the answer says where it is.
			if task.Task, err = s.Tasks.Get(ctx, taskID); err != nil {
				return err
			}
			if task.Items, err = s.itemsOf(ctx, taskID); err != nil {
				return err
			}
			open, err := s.openOf(ctx, taskID)
			if err != nil || open == nil {
				return err
			}
			task.Open, task.ShowsOnNowFrom = open.ID, showsOnNowFrom(old, &schedule.Occurrence{Due: open.Due}, today)
			return nil
		}
		res, err := schedule.Resume(engineTask(old), today)
		if err != nil {
			return err
		}
		if res.Open == nil {
			return ErrTaskEnded
		}
		if err := s.checkRoom(ctx); err != nil {
			return err
		}
		if task.Task, err = s.Tasks.Resume(ctx, taskID); err != nil {
			return err
		}
		if _, err := s.Occurrences.Open(ctx, occurrenceID, taskID, res.Open.Due, now); err != nil {
			return err
		}
		task.Open, task.ShowsOnNowFrom = occurrenceID, showsOnNowFrom(task.Task, res.Open, today)
		changed = true
		task.Items, err = s.itemsOf(ctx, taskID)
		return err
	})
	if err != nil {
		return SavedTask{}, err
	}
	if changed {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "task resumed", changeAttrs(taskID, occurrenceID)...)
		s.publish(ctx)
	}
	return task, nil
}

// Delete deletes a task of any kind, paused or not: the task is first
// brought up to date on today, then what is still open is closed silently,
// as discarded by the member on today (the engine's Delete), and the task is
// marked deleted by the member. The task and its occurrences are kept, and
// nothing returns them again: every later operation on the task is
// ErrTaskNotFound, and on its occurrences as for one that does not exist (an
// undo, as for one that cannot be brought back). A task that is not the
// household's, or deleted already, is ErrTaskNotFound.
func (s *TaskService) Delete(ctx context.Context, taskID uuid.UUID) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	if err := s.allow(ctx, id.MemberID); err != nil {
		return err
	}
	var closed uuid.UUID
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		old, err := s.lockTask(ctx, taskID)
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
		if closed, err = s.closeSilently(ctx, old, today, now, id.MemberID, schedule.Delete); err != nil {
			return err
		}
		err = s.Tasks.Delete(ctx, taskID, id.MemberID, now)
		if errors.Is(err, store.ErrNotFound) {
			return ErrTaskNotFound
		}
		return err
	})
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "task deleted", changeAttrs(taskID, closed)...)
	s.publish(ctx)
	return nil
}

// lockTask takes the household's lock on its tasks, then the task's row, and
// returns the task: the order every change to tasks takes its locks in. A
// task that is not the household's, or deleted, is ErrTaskNotFound.
func (s *TaskService) lockTask(ctx context.Context, taskID uuid.UUID) (store.Task, error) {
	if err := s.lock(ctx); err != nil {
		return store.Task{}, err
	}
	task, err := s.Tasks.GetForUpdate(ctx, taskID)
	if errors.Is(err, store.ErrNotFound) {
		return store.Task{}, ErrTaskNotFound
	}
	return task, err
}

// closeSilently brings the task up to date on today, by nobody, as the job
// would have, then records what decide (the engine's Pause or Delete) closes
// of what is left open, by the member: it returns that occurrence's id, or
// the nil id when nothing was open.
func (s *TaskService) closeSilently(ctx context.Context, task store.Task, today schedule.Date, now time.Time, member uuid.UUID,
	decide func(schedule.Task, *schedule.Occurrence, schedule.Date) (schedule.Result, error)) (uuid.UUID, error) {
	stored, err := s.openOf(ctx, task.ID)
	if err != nil {
		return uuid.Nil, err
	}
	if stored, _, err = s.rollTask(ctx, task, stored, today, now); err != nil {
		return uuid.Nil, err
	}
	var open *schedule.Occurrence
	if stored != nil {
		open = &schedule.Occurrence{Due: stored.Due}
	}
	res, err := decide(engineTask(task), open, today)
	if err != nil {
		return uuid.Nil, err
	}
	if _, err := s.record(ctx, task.ID, stored, res, now, &member); err != nil {
		return uuid.Nil, err
	}
	if stored == nil {
		return uuid.Nil, nil
	}
	return stored.ID, nil
}

// changeAttrs are what the log line of a change of a task's state carries:
// the task's id and the occurrence it closed or opened (when there is one),
// ids only.
func changeAttrs(taskID, occurrenceID uuid.UUID) []slog.Attr {
	attrs := []slog.Attr{slog.String(observability.KeyTaskID, taskID.String())}
	if occurrenceID != uuid.Nil {
		attrs = append(attrs, slog.String(observability.KeyOccurrenceID, occurrenceID.String()))
	}
	return attrs
}
