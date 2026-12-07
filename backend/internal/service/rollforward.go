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
//
// The job and GetNow walk a household's due tasks (walk) one caller at a
// time: in this process through walkLocks, without holding a database
// connection; across instances through the household's roll-forward lock
// (store.RollForwardLock), each waited for at most rollForwardWait. A caller
// that waited finds, reading again, that nothing is left to do.
//
// A walk uses one database connection at a time: the roll-forward lock is
// held on one connection, and the walk's reads and each task's transaction
// run on it, one after the other. Callers of different households can each
// hold one at once; none waits for a second, so they cannot starve the pool
// between them. Locks are taken in this order: the process's walk lock,
// a connection, the household's roll-forward lock, then one task row at a
// time (each in its own transaction, so a task's row is let go before the
// next is taken). Edits, undos and the other changes take a connection,
// then the household's tasks lock, the task row, then a member or room row,
// and never the walk lock or the roll-forward lock, so no wait can go round
// in a circle.

// Log keys of the roll-forward job's summary.
const (
	keyHouseholds       = "households"        // households visited
	keyHouseholdsFailed = "households_failed" // households whose visit failed
	keyTasks            = "tasks"             // tasks brought up to date
)

// RollForwardSummary is what one run of the job did.
type RollForwardSummary struct {
	Households int // households visited and brought up to date
	Failed     int // households whose visit failed (put off, tried again later)
	Tasks      int // tasks that changed
}

const (
	// rollForwardWait is how long a caller waits for another walk of the
	// same household in this process, as the database's own bound on the
	// household's roll-forward lock.
	rollForwardWait = 2 * time.Second
	// rollForwardBackoff is how far a household whose visit failed is put
	// off, so that it does not stay first in every batch and keep the
	// households behind it waiting.
	rollForwardBackoff = 5 * time.Minute
	// maxRollForwardBatches is the most batches one run takes: past that,
	// the next run carries on.
	maxRollForwardBatches = 100
)

// errNoRollForward: RollForwardDue was called on a service built without
// IdentityTx and RollForward, a wiring mistake.
var errNoRollForward = errors.New("the task service cannot find the households to bring up to date")

// errTasksNotRolled: some tasks of the household could not be brought up to
// date (each is logged); the others were.
var errTasksNotRolled = errors.New("some tasks of the household could not be brought up to date")

// RollForwardDue brings up to date the tasks of every household whose day
// has turned since it was last visited (store.RollForwardRepository), each
// household on its own, then records when its next day starts.
//
// It takes batches of due households until a batch is smaller than
// store.RollForwardBatch, holds no household this run has not seen, or
// maxRollForwardBatches were taken. A household whose visit fails is logged
// at Error and put off by rollForwardBackoff, so the next batch holds the
// households behind it; the others carry on. A household another caller is
// walking at the moment is passed over: that caller brings it up to date.
// It logs nothing else itself (RollForwarder logs the run).
func (s *TaskService) RollForwardDue(ctx context.Context) (RollForwardSummary, error) {
	var sum RollForwardSummary
	if s.IdentityTx == nil || s.RollForward == nil {
		return sum, errNoRollForward
	}
	seen := make(map[uuid.UUID]bool)
	for range maxRollForwardBatches {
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
			// A household whose visit failed and could not be put off stays
			// due: it is not visited twice in one run.
			if seen[id] {
				continue
			}
			seen[id], fresh = true, fresh+1
			if err := ctx.Err(); err != nil {
				return sum, err
			}
			hctx := observability.WithHouseholdID(tenant.With(ctx, id), id.String())
			n, err := s.rollHousehold(hctx)
			sum.Tasks += n
			switch {
			case err == nil:
				sum.Households++
			case ctx.Err() != nil:
				return sum, ctx.Err()
			case errors.Is(err, ErrTasksBusy):
				// Another instance, or Now, is walking it.
				observability.FromContext(hctx).LogAttrs(hctx, slog.LevelDebug, "household passed over: another is bringing it up to date")
			default:
				sum.Failed++
				log := observability.FromContext(hctx)
				log.LogAttrs(hctx, slog.LevelError, "bringing a household's tasks up to date failed", observability.Err(err))
				if err := s.putOff(hctx); err != nil {
					log.LogAttrs(hctx, slog.LevelError, "putting off a household's next visit failed", observability.Err(err))
				}
			}
		}
		if fresh == 0 || len(due) < store.RollForwardBatch {
			return sum, nil
		}
	}
	return sum, nil
}

// putOff moves the context's household's next visit rollForwardBackoff
// ahead.
func (s *TaskService) putOff(ctx context.Context) error {
	at := s.now().Add(rollForwardBackoff)
	return s.Tx.Do(ctx, func(ctx context.Context) error {
		return s.Households.SetRollForwardAt(ctx, at)
	})
}

// rollHousehold brings the tasks of the context's household up to date and
// moves its next visit to the start of its next day. It returns how many
// tasks changed. When a task could not be brought up to date, the others
// still are, and the next visit is left to the caller (errTasksNotRolled).
func (s *TaskService) rollHousehold(ctx context.Context) (int, error) {
	w, err := s.walk(ctx)
	if errors.Is(err, store.ErrNotFound) {
		return 0, nil // the household is gone
	}
	if err != nil {
		return w.changed, err
	}
	if w.failed > 0 {
		return w.changed, errTasksNotRolled
	}
	// The next visit: when the day after the one just brought up to date
	// starts. If that moment has already passed (the day turned while this
	// ran), the household is due again at once.
	next := dayStart(w.today.AddDays(1), w.loc)
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		return s.Households.SetRollForwardAt(ctx, next)
	})
	if err != nil {
		return w.changed, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelDebug, "household brought up to date",
		slog.Int(keyTasks, w.changed), slog.Time(keyNextAt, next))
	return w.changed, nil
}

// keyNextAt is when the household is next to be brought up to date.
const keyNextAt = "next_at"

// walked is what one walk of a household found and did.
type walked struct {
	today   schedule.Date  // the household's day when the walk read it
	loc     *time.Location // the household's time zone
	changed int            // tasks brought up to date
	failed  int            // due tasks that could not be (each logged)
}

// walk brings the due tasks of the context's household up to date, as the
// only caller doing so for this household: it waits for another walk of the
// household, in this process and then across instances (at most
// rollForwardWait each; past that ErrTasksBusy), then reads the open
// occurrences again, under that lock, and walks what is due then (nothing,
// when it waited for another walk). Each task is brought up to date in its
// own transaction (rollTasks); one that fails is logged at Error and the
// others carry on. Every transaction runs on the connection holding the
// roll-forward lock. Once the lock is given back, the household's open
// screens are told when anything changed.
func (s *TaskService) walk(ctx context.Context) (walked, error) {
	household, ok := tenant.From(ctx)
	if !ok {
		return walked{}, errors.New("no household to bring up to date")
	}
	if s.RollForwardLock == nil {
		return walked{}, errNoRollForwardLock
	}
	release, err := s.walks.acquire(ctx, household, rollForwardWait)
	if err != nil {
		return walked{}, err
	}
	defer release()
	var w walked
	err = s.RollForwardLock.Hold(ctx, func(ctx context.Context) error {
		var open []store.NowOccurrence
		var err error
		if w.today, w.loc, open, err = s.readOpen(ctx); err != nil {
			return err
		}
		w.changed, w.failed, err = s.rollTasks(ctx, dueTasks(open, w.today), w.loc)
		return err
	})
	if errors.Is(err, store.ErrTasksBusy) {
		err = ErrTasksBusy
	}
	if w.changed > 0 {
		s.publishTo(ctx, household)
	}
	return w, err
}

// errNoRollForwardLock: the service was built without its roll-forward
// lock, a wiring mistake.
var errNoRollForwardLock = errors.New("the task service has no roll-forward lock")

// walkLocks lets one walk of a household run at a time in this process, so
// that callers who arrive together wait without holding a database
// connection. The zero value is ready; an entry lives while someone holds
// or waits for it.
type walkLocks struct {
	mu sync.Mutex
	m  map[uuid.UUID]*walkLock
}

type walkLock struct {
	turn  chan struct{} // holds a token while the walk runs
	users int           // holder and waiters
}

// acquire waits at most wait for the household's walk; past that it
// returns ErrTasksBusy. release ends the turn.
func (l *walkLocks) acquire(ctx context.Context, household uuid.UUID, wait time.Duration) (release func(), err error) {
	l.mu.Lock()
	if l.m == nil {
		l.m = make(map[uuid.UUID]*walkLock)
	}
	w := l.m[household]
	if w == nil {
		w = &walkLock{turn: make(chan struct{}, 1)}
		l.m[household] = w
	}
	w.users++
	l.mu.Unlock()
	done := func() {
		l.mu.Lock()
		defer l.mu.Unlock()
		if w.users--; w.users == 0 {
			delete(l.m, household)
		}
	}
	timer := time.NewTimer(wait)
	defer timer.Stop()
	select {
	case w.turn <- struct{}{}:
		return func() { <-w.turn; done() }, nil
	case <-timer.C:
		done()
		return nil, ErrTasksBusy
	case <-ctx.Done():
		done()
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
// when it ends, or store.ErrConnectionLost: once the connection the walk
// runs on is gone, every task after it would fail the same way, so the walk
// stops there and fails as a whole.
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
			_, rolled, err = s.rollTask(ctx, task, stored, dateIn(now, loc), now)
			return err
		})
		switch {
		case err != nil && ctx.Err() != nil:
			return changed, failed, ctx.Err()
		case errors.Is(err, store.ErrConnectionLost):
			return changed, failed, err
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

// dayStart is the moment day d starts in loc: the first moment whose date
// in loc is d, so that a day turns once. That is its midnight; the earlier
// of its two midnights when the clocks go back over midnight; or, when they
// jump forward over midnight (so that midnight never happens), the moment
// they jump. A day the zone skipped whole starts where the next day does.
//
// It walks the zone's periods (each with one offset from UTC) across a
// window around d, considering each period's midnight and its start, and
// keeps the earliest candidate that is on d with the moment before it on an
// earlier day: whatever Go reports about a period, only real starts of d
// are kept. Go computes the periods after the tz data's last transition
// from the zone's rule, and there it can report a period ending at the very
// instant asked about: the walk then steps a minute on, so it always moves
// forward. It takes at most dayStartSteps steps; past that it searches the
// window minute by minute instead (scanDayStart). That search is not an
// exception: with Go's embedded tz data, in every zone with daylight saving
// (Paris, Cairo, ...), the days around each leap-year turn from 2028-12-30
// on (2028-12-30 to 2029-01-02, 2032-12-30 to 2033-01-02, ...) report such
// a period for longer than the walk's steps, and always fall back to it. It
// costs a few thousand cheap steps; do not drop it as dead code.
func dayStart(d schedule.Date, loc *time.Location) time.Time {
	return dayStartFrom(d, loc, 0)
}

func dayStartFrom(d schedule.Date, loc *time.Location, skipped int) time.Time {
	midnight := time.Date(d.Year, d.Month, d.Day, 0, 0, 0, 0, time.UTC)
	lo, hi := midnight.Add(-dayStartWindow), midnight.Add(dayStartWindow)
	var first time.Time
	consider := func(t time.Time) {
		if !startsDay(t, d, loc) || (!first.IsZero() && !t.Before(first)) {
			return
		}
		first = t
	}
	x, walked := lo, false
	for range dayStartSteps {
		local := x.In(loc)
		start, end := local.ZoneBounds()
		_, offset := local.Zone()
		consider(midnight.Add(-time.Duration(offset) * time.Second)) // d's midnight on this period's clock
		if !start.IsZero() {
			consider(start) // the clocks may have jumped over d's midnight
		}
		if end.IsZero() || !end.Before(hi) {
			walked = true
			break
		}
		if end.After(x) {
			x = end
		} else {
			x = x.Add(time.Minute) // a period reported as ending where it was asked about
		}
	}
	if !walked {
		first = scanDayStart(d, loc, lo, hi)
	}
	if first.IsZero() {
		if skipped < 2 { // a zone skips a day whole at most once in a row
			return dayStartFrom(d.AddDays(1), loc, skipped+1)
		}
		return time.Date(d.Year, d.Month, d.Day, 0, 0, 0, 0, loc)
	}
	return first
}

// startsDay reports whether d starts at t in loc: t is on d and the moment
// before it on another day.
func startsDay(t time.Time, d schedule.Date, loc *time.Location) bool {
	return dateIn(t, loc) == d && dateIn(t.Add(-time.Nanosecond), loc) != d
}

// scanDayStart finds the first moment of d between lo and hi a minute at a
// time, then to the nanosecond within the minute; zero when d never comes.
func scanDayStart(d schedule.Date, loc *time.Location, lo, hi time.Time) time.Time {
	for t := lo; t.Before(hi); t = t.Add(time.Minute) {
		if dateIn(t, loc) != d {
			continue
		}
		// d starts within the minute before t: narrow it down.
		before, after := t.Add(-time.Minute), t
		for after.Sub(before) > time.Nanosecond {
			mid := before.Add(after.Sub(before) / 2)
			if dateIn(mid, loc) == d {
				after = mid
			} else {
				before = mid
			}
		}
		return after
	}
	return time.Time{}
}

const (
	// dayStartWindow bounds, either side of d's midnight in UTC, where
	// dayStart looks for d's first moment: every offset in the tz database
	// is well within a day of UTC.
	dayStartWindow = 30 * time.Hour
	// dayStartSteps bounds dayStart's walk over the zone's periods: a
	// window holds a handful of periods.
	dayStartSteps = 256
)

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
