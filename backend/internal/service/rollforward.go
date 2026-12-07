package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// Bringing tasks up to date ("rolling them forward"): when a day ends, an
// auto-discard occurrence of that day expires (and a repeating task's next
// one follows), and a calendar occurrence that stays until handled is
// replaced once the next date of its rule arrives. The scheduling engine's
// RollForward decides; this file stores what it decides, by nobody.
//
// Three callers share it. The job (RollForwardDue, run by RollForwarder)
// visits every household whose day has turned. GetNow brings up to date
// what the job has not reached yet, so nothing stale is ever shown. And
// every change to a task brings that task up to date under its lock first
// (Update, Undo; Complete and Discard refuse an occurrence the engine says
// is no longer there), so nothing stale is acted on. Between two day
// changes, therefore, no task becomes due: the job visits each household
// once a day.

// Log keys of the roll-forward job's summary.
const (
	keyHouseholds       = "households"        // households visited
	keyHouseholdsFailed = "households_failed" // households whose visit failed
	keyTasks            = "tasks"             // tasks brought up to date
)

// RollForwardSummary is what one run of the job did.
type RollForwardSummary struct {
	Households int // households visited and brought up to date
	Failed     int // households whose visit failed (tried again next run)
	Tasks      int // tasks that changed
}

// errNoRollForward: RollForwardDue was called on a service built without
// IdentityTx and RollForward, a wiring mistake.
var errNoRollForward = errors.New("the task service cannot find the households to bring up to date")

// RollForwardDue brings up to date the tasks of every household whose day
// has turned since it was last visited (store.RollForwardRepository), each
// household on its own, then records when its next day starts. One
// household's failure is logged at Error and does not stop the others; it
// stays due and is tried again by the next run. Several instances may run
// it at once: each task is changed under its row's lock, after reading it
// again, so the second to arrive finds nothing to do. It logs nothing else
// itself (RollForwarder logs the run).
func (s *TaskService) RollForwardDue(ctx context.Context) (RollForwardSummary, error) {
	var sum RollForwardSummary
	if s.IdentityTx == nil || s.RollForward == nil {
		return sum, errNoRollForward
	}
	seen := make(map[uuid.UUID]bool)
	for {
		var due []uuid.UUID
		err := s.IdentityTx.Do(ctx, func(ctx context.Context) error {
			var err error
			due, err = s.RollForward.Due(ctx)
			return err
		})
		if err != nil {
			return sum, err
		}
		fresh := 0
		for _, id := range due {
			// A household that failed stays due: it is not visited twice in
			// one run.
			if seen[id] {
				continue
			}
			seen[id], fresh = true, fresh+1
			if err := ctx.Err(); err != nil {
				return sum, err
			}
			hctx := observability.WithHouseholdID(tenant.With(ctx, id), id.String())
			n, err := s.rollHousehold(hctx)
			if err != nil {
				if ctx.Err() != nil {
					return sum, ctx.Err()
				}
				sum.Failed++
				observability.FromContext(hctx).LogAttrs(hctx, slog.LevelError, "bringing a household's tasks up to date failed", observability.Err(err))
				continue
			}
			sum.Households++
			sum.Tasks += n
		}
		if fresh == 0 || len(due) < store.RollForwardBatch {
			return sum, nil
		}
	}
}

// rollHousehold brings the tasks of the context's household up to date and
// moves its next visit to the start of its next day. It returns how many
// tasks changed, and tells the household's open screens when any did.
func (s *TaskService) rollHousehold(ctx context.Context) (int, error) {
	household, _ := tenant.From(ctx)
	today, loc, open, err := s.readOpen(ctx)
	if errors.Is(err, store.ErrNotFound) {
		return 0, nil // the household is gone
	}
	if err != nil {
		return 0, err
	}
	changed, err := s.rollTasks(ctx, dueTasks(open, today))
	if changed > 0 {
		s.publishTo(ctx, household)
	}
	if err != nil {
		return changed, err
	}
	// The next visit: when the day after the one just brought up to date
	// starts. If that moment has already passed (the day turned while this
	// ran), the household is due again at once.
	next := dayStart(today.AddDays(1), loc)
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		return s.Households.SetRollForwardAt(ctx, next)
	})
	if err != nil {
		return changed, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelDebug, "household brought up to date",
		slog.Int(keyTasks, changed), slog.Time(keyNextAt, next))
	return changed, nil
}

// keyNextAt is when the household is next to be brought up to date.
const keyNextAt = "next_at"

// readOpen reads, in one household transaction, the household's day (and
// time zone) and its open occurrences.
func (s *TaskService) readOpen(ctx context.Context) (schedule.Date, *time.Location, []store.NowOccurrence, error) {
	var today schedule.Date
	var loc *time.Location
	var open []store.NowOccurrence
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		h, err := s.Households.Get(ctx)
		if err != nil {
			return err
		}
		if today, loc, err = householdDay(h, s.now()); err != nil {
			return err
		}
		open, err = s.Occurrences.ListOpen(ctx)
		return err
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

// rollTasks brings each task up to date, each in its own transaction that
// holds the task's row, reads its open occurrence again and reads the clock
// once the row is held: what another request or instance did meanwhile is
// seen, and a task already up to date is left alone. Holding one task's row
// at a time, and nothing else, it takes its locks in the one order every
// change follows and waits for nobody holding another lock. It returns how
// many tasks changed.
func (s *TaskService) rollTasks(ctx context.Context, ids []uuid.UUID) (int, error) {
	changed := 0
	for _, id := range ids {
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
			today, err := s.today(ctx, now)
			if err != nil {
				return err
			}
			_, rolled, err = s.rollTask(ctx, task, stored, today, now)
			return err
		})
		if err != nil {
			return changed, err
		}
		if rolled {
			changed++
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelDebug, "task brought up to date", slog.String(observability.KeyTaskID, id.String()))
		}
	}
	return changed, nil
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
	return dateIn(now, loc), loc, nil
}

// dateIn is the date at t in loc.
func dateIn(t time.Time, loc *time.Location) schedule.Date {
	t = t.In(loc)
	return schedule.Date{Year: t.Year(), Month: t.Month(), Day: t.Day()}
}

// dayStart is the moment day d starts in loc: its midnight, or, in a zone
// whose clocks jump forward at midnight that day (so that midnight never
// happens), the moment they jump. Either way it is the first moment whose
// date in loc is d, so a day turns exactly once.
func dayStart(d schedule.Date, loc *time.Location) time.Time {
	t := time.Date(d.Year, d.Month, d.Day, 0, 0, 0, 0, loc)
	if dateIn(t, loc).Before(d) {
		// time.Date placed the missing midnight before the jump, on the
		// day before: the day starts where that offset ends.
		if _, end := t.ZoneBounds(); !end.IsZero() && dateIn(end, loc) == d {
			t = end
		}
	}
	return t
}

// RollForwarder runs the roll-forward job once at start and then every
// interval, until ctx is cancelled.
type RollForwarder struct {
	Tasks    *TaskService
	Interval time.Duration
	// Now is the clock the run's duration is measured with; time.Now when
	// nil.
	Now func() time.Time
}

// Run runs the job until ctx is cancelled. A run that visited a household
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
		w.RunOnce(ctx)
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
	sum, err := w.Tasks.RollForwardDue(ctx)
	attrs := []slog.Attr{
		observability.DurationMS(now().Sub(start)),
		slog.Int(keyHouseholds, sum.Households), slog.Int(keyHouseholdsFailed, sum.Failed), slog.Int(keyTasks, sum.Tasks),
	}
	switch {
	case ctx.Err() != nil:
		// Stopping: whatever failed, failed because of it.
	case err != nil:
		log.LogAttrs(ctx, slog.LevelError, "rolling tasks forward failed", append(attrs, observability.Err(err))...)
	case sum.Households+sum.Failed > 0:
		log.LogAttrs(ctx, slog.LevelInfo, "tasks rolled forward", attrs...)
	default:
		log.LogAttrs(ctx, slog.LevelDebug, "tasks rolled forward", attrs...)
	}
}
