package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"sync"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Bringing tasks up to date ("rolling them forward"): when a day ends, an
// auto-discard occurrence of that day expires (and a repeating task's next
// one follows), and a calendar occurrence that stays until handled is
// replaced once the next date of its rule arrives. The scheduling engine's
// RollForward decides; this file stores what it decides, by nobody.
//
// Three callers share it. The job (RollForwardDue, run by RollForwarder)
// runs it when the household's day has turned. GetNow brings up to date
// what the job has not reached yet, so nothing stale is ever shown. And
// every change to a task brings that task up to date under its lock first
// (Update, Undo; Complete and Discard refuse an occurrence the engine says
// is no longer there), so nothing stale is acted on. Between two day
// changes, therefore, no task becomes due: the job does its work once a day.
//
// The job and GetNow walk the due tasks (walk) one caller at a time, each
// waiting at most rollForwardWait for its turn. A caller that waited finds,
// reading again, that nothing is left to do. A walk takes one task row at a
// time, each in its own transaction, so a task's row is let go before the next
// is taken, and nothing that holds a lock in the database waits for a walk's
// turn: no wait can go round in a circle.

// Log keys of the roll-forward job.
const (
	keyTasks  = "tasks"   // tasks brought up to date
	keyNextAt = "next_at" // when the tasks are next to be brought up to date
)

const (
	// rollForwardWait is how long a caller waits for another walk.
	rollForwardWait = 2 * time.Second
	// rollForwardBackoff is how long after a failure the job tries again.
	rollForwardBackoff = 5 * time.Minute
)

// errTasksNotRolled: some tasks could not be brought up to date (each is
// logged); the others were.
var errTasksNotRolled = errors.New("some tasks could not be brought up to date")

// errRollPanicked: bringing the tasks up to date panicked.
var errRollPanicked = errors.New("bringing the tasks up to date panicked")

// RollForwardDue brings the tasks up to date when the household's day has
// turned since that was last done, and says whether it had and how many tasks
// changed. After a failure it is put off by rollForwardBackoff. ErrTasksBusy
// when another caller is doing it at the moment, and will have done it.
func (s *TaskService) RollForwardDue(ctx context.Context) (due bool, tasks int, err error) {
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		due, err = s.Households.RollForwardIsDue(ctx, s.now())
		return err
	})
	if err != nil || !due {
		return false, 0, err
	}
	// A panic is a failure like another: it is put off too.
	err = errRollPanicked
	observability.Guard(ctx, func() { tasks, err = s.bringUpToDate(ctx) })
	if err != nil && ctx.Err() == nil && !errors.Is(err, ErrTasksBusy) {
		at := s.now().Add(rollForwardBackoff)
		putOff := s.Tx.Do(ctx, func(ctx context.Context) error { return s.Households.PutOffRollForward(ctx, at) })
		err = errors.Join(err, putOff)
	}
	return true, tasks, err
}

// bringUpToDate brings the tasks up to date and records the start of the
// household's next day as the time to do it again. It returns how many tasks
// changed. When a task could not be brought up to date, the others still are,
// and the household stays due (errTasksNotRolled).
func (s *TaskService) bringUpToDate(ctx context.Context) (int, error) {
	w, err := s.walk(ctx)
	if err != nil {
		return w.changed, err
	}
	if w.failed > 0 {
		return w.changed, errTasksNotRolled
	}
	// If that moment has already passed (the day turned while this ran), the
	// household is due again at once.
	next := schedule.DayStart(w.today.AddDays(1), w.loc)
	var written bool
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		written, err = s.Households.SetRollForwardAt(ctx, next, w.loc.String())
		return err
	})
	if err != nil {
		return w.changed, err
	}
	log := observability.FromContext(ctx)
	if !written {
		// The owner changed the time zone while this ran: next was worked out
		// for the old one. The household is left due, and the next run works it
		// out again.
		log.LogAttrs(ctx, slog.LevelDebug, "next roll forward not recorded: the time zone changed meanwhile")
		return w.changed, nil
	}
	log.LogAttrs(ctx, slog.LevelDebug, "tasks brought up to date", slog.Int(keyTasks, w.changed), slog.Time(keyNextAt, next))
	return w.changed, nil
}

// walked is what one walk found and did.
type walked struct {
	today   schedule.Date  // the household's day when the walk read it
	loc     *time.Location // the household's time zone
	changed int            // tasks brought up to date
	failed  int            // due tasks that could not be (each logged)
}

// walk brings the due tasks up to date, as the only caller doing so: it waits
// for its turn (at most rollForwardWait; past that ErrTasksBusy), then reads
// the open occurrences and walks what is due then (nothing, when it waited for
// another walk). Each task is brought up to date in its own transaction
// (rollTasks); one that fails is logged at Error and the others carry on. The
// open screens are told when anything changed.
func (s *TaskService) walk(ctx context.Context) (walked, error) {
	release, err := s.walks.acquire(ctx, rollForwardWait)
	if err != nil {
		return walked{}, err
	}
	defer release()
	var (
		w    walked
		open []store.NowOccurrence
	)
	if w.today, w.loc, open, err = s.readOpen(ctx, nil); err != nil {
		return w, err
	}
	w.changed, w.failed, err = s.rollTasks(ctx, dueTasks(open, w.today), w.loc)
	if w.changed > 0 {
		s.publish(ctx)
	}
	return w, err
}

// turns lets one caller at a time through. The zero value is ready.
type turns struct {
	once sync.Once
	turn chan struct{} // holds a token while someone has the turn
}

// acquire waits at most wait for the turn; past that it returns ErrTasksBusy.
// release ends the turn.
func (t *turns) acquire(ctx context.Context, wait time.Duration) (release func(), err error) {
	t.once.Do(func() { t.turn = make(chan struct{}, 1) })
	timer := time.NewTimer(wait)
	defer timer.Stop()
	select {
	case t.turn <- struct{}{}:
		return func() { <-t.turn }, nil
	case <-timer.C:
		return nil, ErrTasksBusy
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}

// rollTasks brings each task up to date, each in its own transaction that
// holds the task's row, reads its open occurrence again and reads the clock
// once the row is held: what another request did meanwhile is seen, and a
// task already up to date is left alone. Holding one task's row at a time,
// it waits for nobody holding another lock. "Today" is the clock's date in
// loc, the household's time zone read by the walk. A task that cannot be
// brought up to date is logged at Error and the others carry on. It returns
// how many tasks changed and how many failed; its error is the context's,
// when it ends.
func (s *TaskService) rollTasks(ctx context.Context, ids []uuid.UUID, loc *time.Location) (changed, failed int, err error) {
	log := observability.FromContext(ctx)
	for _, id := range ids {
		if err := ctx.Err(); err != nil {
			return changed, failed, err
		}
		var rolled bool
		err := s.Tx.Do(ctx, func(ctx context.Context) error {
			task, err := s.Tasks.GetForUpdate(ctx, id)
			if errors.Is(err, store.ErrNotFound) {
				return nil
			}
			if err != nil {
				return err
			}
			stored, err := s.openOf(ctx, id)
			if err != nil {
				return err
			}
			now := s.now()
			_, rolled, err = s.rollTask(ctx, task, stored, schedule.DateIn(now, loc), now)
			return err
		})
		switch {
		case err != nil && ctx.Err() != nil:
			return changed, failed, ctx.Err()
		case err != nil:
			failed++
			log.LogAttrs(ctx, slog.LevelError, "bringing a task up to date failed",
				slog.String(observability.KeyTaskID, id.String()), observability.Err(err))
		case rolled:
			changed++
			log.LogAttrs(ctx, slog.LevelDebug, "task brought up to date", slog.String(observability.KeyTaskID, id.String()))
		}
	}
	return changed, failed, nil
}

// readOpen reads the household's day (and time zone) and its open
// occurrences, then runs also (when not nil), all in one snapshot
// (DoSnapshot): each statement sees the database at the same moment, so a
// task paused or resumed meanwhile is seen on one side of that change by
// every statement, never open in one and paused in another, nor in neither.
// Nothing in it writes.
func (s *TaskService) readOpen(ctx context.Context, also func(ctx context.Context) error) (schedule.Date, *time.Location, []store.NowOccurrence, error) {
	var today schedule.Date
	var loc *time.Location
	var open []store.NowOccurrence
	err := s.Tx.DoSnapshot(ctx, func(ctx context.Context) error {
		h, err := s.Households.Get(ctx)
		if err != nil {
			return err
		}
		if today, loc, err = householdDay(h, s.now()); err != nil {
			return err
		}
		if open, err = s.Occurrences.ListOpen(ctx); err != nil || also == nil {
			return err
		}
		return also(ctx)
	})
	return today, loc, open, err
}

// dueTasks returns the tasks among open whose open occurrence the engine
// would change on today. Deciding costs no query.
func dueTasks(open []store.NowOccurrence, today schedule.Date) []uuid.UUID {
	var due []uuid.UUID
	for _, o := range open {
		if isDue(o.Task, o.Due, today) {
			due = append(due, o.Task.ID)
		}
	}
	return due
}

// isDue reports whether the task's open occurrence, dated due, is no longer
// what the engine would have open on today. A task the engine cannot read
// is not due (it is reported where it is acted on).
func isDue(t store.Task, due schedule.Date, today schedule.Date) bool {
	res, err := schedule.RollForward(engineTask(t), &schedule.Occurrence{Due: due}, today)
	return err == nil && len(res.Closed) > 0
}

// rollTask brings one task up to date on today, in the caller's transaction,
// which holds the task's row. stored is its open occurrence (nil when it has
// none). What the engine's RollForward closes is recorded by nobody. It
// returns the task's open occurrence afterwards (nil when none) and whether
// anything changed.
func (s *TaskService) rollTask(ctx context.Context, task store.Task, stored *store.Occurrence, today schedule.Date, now time.Time) (*store.Occurrence, bool, error) {
	if stored == nil {
		return nil, false, nil
	}
	res, err := schedule.RollForward(engineTask(task), &schedule.Occurrence{Due: stored.Due}, today)
	if err != nil {
		return nil, false, err
	}
	if len(res.Closed) == 0 {
		return stored, false, nil
	}
	next, err := s.record(ctx, task.ID, stored, res, now, nil)
	return next, true, err
}

// record writes an engine result for a task whose stored open occurrence is
// stored (nil when it has none). A closure of the stored occurrence updates
// it, by the member by when one caused it (an expiry is always by nobody);
// a closure of an occurrence that was never stored (one missed while nobody
// looked) is inserted closed, by nobody. When the result's open occurrence
// is a new one (something was closed, or nothing was open), it is opened.
// It returns the occurrence open afterwards: the new one, stored when it is
// kept, nil when none.
func (s *TaskService) record(ctx context.Context, taskID uuid.UUID, stored *store.Occurrence, res schedule.Result, now time.Time, by *uuid.UUID) (*store.Occurrence, error) {
	closedStored := false
	var history []store.ClosedOccurrence
	for _, c := range res.Closed {
		if !c.Existing {
			id, err := uuid.NewV7()
			if err != nil {
				return nil, fmt.Errorf("occurrence id: %w", err)
			}
			history = append(history, store.ClosedOccurrence{ID: id, Due: c.Due, State: c.State, On: c.On})
			continue
		}
		if stored == nil || closedStored {
			return nil, errUnstoredClosure
		}
		actor := by
		if c.State == schedule.Expired {
			actor = nil
		}
		if err := s.Occurrences.Close(ctx, stored.ID, store.Action{State: c.State, On: c.On, By: actor, At: now}); err != nil {
			return nil, err
		}
		closedStored = true
	}
	// Inserted after the stored one is closed and before the new one opens,
	// with ids from the same clock: the new one stays the task's latest.
	if err := s.Occurrences.Record(ctx, taskID, history, now); err != nil {
		return nil, err
	}
	if res.Open == nil {
		return nil, nil
	}
	if stored != nil && !closedStored {
		return stored, nil // kept
	}
	id, err := uuid.NewV7()
	if err != nil {
		return nil, fmt.Errorf("occurrence id: %w", err)
	}
	o, err := s.Occurrences.Open(ctx, id, taskID, res.Open.Due, now)
	if err != nil {
		return nil, err
	}
	return &o, nil
}

// openOf returns the task's open occurrence, or nil when it has none.
func (s *TaskService) openOf(ctx context.Context, taskID uuid.UUID) (*store.Occurrence, error) {
	o, err := s.Occurrences.GetOpen(ctx, taskID)
	if errors.Is(err, store.ErrNotFound) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &o, nil
}

// householdDay is the household's day at now, and its time zone.
func householdDay(h store.Household, now time.Time) (schedule.Date, *time.Location, error) {
	loc, err := time.LoadLocation(h.TimeZone)
	if err != nil {
		return schedule.Date{}, nil, fmt.Errorf("load the household's time zone: %w", err)
	}
	return schedule.DateIn(now, loc), loc, nil
}

// RollForwarder runs the roll-forward job once at start and then every
// interval, until ctx is cancelled.
type RollForwarder struct {
	Tasks    *TaskService
	Interval time.Duration
	Metrics  *observability.RollForwardMetrics
	// Now is the clock the run's duration is measured with; time.Now when
	// nil.
	Now func() time.Time
}

// Run runs the job until ctx is cancelled. A run that found the tasks due
// is logged at Info with its duration and what it touched, one that found
// nothing due at Debug, and a failed one at Error; the next tick tries
// again. A run in progress when ctx is cancelled stops at its next query.
func (w RollForwarder) Run(ctx context.Context) {
	log := observability.FromContext(ctx)
	log.LogAttrs(ctx, slog.LevelDebug, "roll-forward job started", observability.Millis(observability.KeyIntervalMS, w.Interval))
	defer log.LogAttrs(ctx, slog.LevelDebug, "roll-forward job stopped")
	ticker := time.NewTicker(w.Interval)
	defer ticker.Stop()
	for {
		// A panic ends this run alone: the next tick runs again.
		observability.Guard(ctx, func() { w.RunOnce(ctx) })
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// RunOnce runs the job once, and logs it as Run does.
func (w RollForwarder) RunOnce(ctx context.Context) {
	now := w.Now
	if now == nil {
		now = time.Now
	}
	log := observability.FromContext(ctx)
	start := now()
	due, tasks, err := w.Tasks.RollForwardDue(ctx)
	elapsed := now().Sub(start)
	if ctx.Err() != nil {
		return // Stopping: whatever failed, failed because of it.
	}
	busy := errors.Is(err, ErrTasksBusy)
	if w.Metrics != nil {
		w.Metrics.RecordRun(elapsed, due, busy, err != nil && !busy)
	}
	attrs := []slog.Attr{observability.DurationMS(elapsed), slog.Int(keyTasks, tasks)}
	switch {
	case busy:
		log.LogAttrs(ctx, slog.LevelDebug, "tasks not rolled forward: another caller is doing it", attrs...)
	case err != nil:
		log.LogAttrs(ctx, slog.LevelError, "rolling tasks forward failed", append(attrs, observability.Err(err))...)
	case due:
		log.LogAttrs(ctx, slog.LevelInfo, "tasks rolled forward", attrs...)
	default:
		log.LogAttrs(ctx, slog.LevelDebug, "no tasks to roll forward: the day has not turned", attrs...)
	}
}
