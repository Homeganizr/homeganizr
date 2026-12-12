package service_test

import (
	"context"
	"errors"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// The fixture's household is in Auckland, where it is Sunday 6 December
// 2026, 12:30.

func weekly(days ...time.Weekday) schedule.Schedule {
	return schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
		Pattern: schedule.ChosenWeekdays, Every: 1, Weekdays: days, From: day(1),
	}}
}

func daily() schedule.Schedule {
	return schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
		Pattern: schedule.EveryInterval, Every: 1, Unit: schedule.Days, From: day(1),
	}}
}

func (f tasksFixture) createWith(t *testing.T, ctx context.Context, in service.TaskInput) store.Task {
	t.Helper()
	f.clock.Advance(time.Second)
	task, err := f.svc.Create(ctx, in)
	require.NoError(t, err)
	return task.Task
}

// statesOf are the task's occurrences' states, by due date.
func (f tasksFixture) statesOf(task uuid.UUID) map[schedule.Date]schedule.State {
	out := make(map[schedule.Date]schedule.State)
	for _, o := range f.repo.occurrences {
		if o.TaskID == task {
			out[o.Due] = o.State
		}
	}
	return out
}

// A calendar task done early answers the next date of its rule, not one
// counted from today; undoing it takes that next one back.
func TestACalendarTaskDoneEarly(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "Bins", weekly(time.Monday, time.Thursday))
	first := f.openOf(t, ctx, task.ID)
	assert.Equal(t, day(7), first.Due)

	next, err := f.svc.Complete(ctx, first.ID)
	require.NoError(t, err)
	assert.Equal(t, day(10), next)
	assert.Equal(t, day(10), f.openOf(t, ctx, task.ID).Due)

	require.NoError(t, f.svc.Undo(ctx, first.ID))
	assert.Equal(t, first.ID, f.openOf(t, ctx, task.ID).ID)
	assert.Equal(t, map[schedule.Date]schedule.State{day(7): schedule.Open}, f.statesOf(task.ID), "the next one is gone")

	next, err = f.svc.Discard(ctx, first.ID)
	require.NoError(t, err)
	assert.Equal(t, day(10), next, "a discard too")
}

// Left out, the miss policy is the kind's default on creation and the
// stored one on edit, even when the kind changes.
func TestTheMissPolicyLeftOut(t *testing.T) {
	f, ctx := newTasksFixture(t)
	cal := f.create(t, ctx, "Bins", weekly(time.Monday))
	assert.Equal(t, schedule.AutoDiscard, cal.Policy)
	once := f.create(t, ctx, "Call", noDate())
	assert.Equal(t, schedule.StaysUntilHandled, once.Policy)
	auto := f.createWith(t, ctx, service.TaskInput{Title: "Milk", Schedule: onDay(9), Policy: schedule.AutoDiscard})
	assert.Equal(t, schedule.AutoDiscard, auto.Policy)

	got, err := f.svc.Update(ctx, cal.ID, service.TaskInput{Title: "Bins", Schedule: onDay(9)})
	require.NoError(t, err)
	assert.Equal(t, schedule.AutoDiscard, got.Policy, "kept, though a one-off's default is the other")
	got, err = f.svc.Update(ctx, once.ID, service.TaskInput{Title: "Call", Schedule: weekly(time.Friday)})
	require.NoError(t, err)
	assert.Equal(t, schedule.StaysUntilHandled, got.Policy, "kept, though a calendar task's default is the other")
}

// A one-off task with no date always stays until handled: it is stored so
// whatever is sent, without a refusal, on creation and on every edit that
// leaves it without a date. Given a date later, it takes the policy sent, or
// the one stored.
func TestAOneOffTaskWithNoDateAlwaysStaysUntilHandled(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.createWith(t, ctx, service.TaskInput{Title: "Call", Schedule: noDate(), Policy: schedule.AutoDiscard})
	assert.Equal(t, schedule.StaysUntilHandled, task.Policy, "what is stored is what is answered")
	assert.Equal(t, schedule.StaysUntilHandled, f.repo.tasks[task.ID].Policy)

	dated := f.createWith(t, ctx, service.TaskInput{Title: "Milk", Schedule: onDay(9), Policy: schedule.AutoDiscard})
	got, err := f.svc.Update(ctx, dated.ID, service.TaskInput{Title: "Milk", Schedule: noDate()})
	require.NoError(t, err)
	assert.Equal(t, schedule.StaysUntilHandled, got.Policy, "its date taken away, it stays until handled")
	got, err = f.svc.Update(ctx, dated.ID, service.TaskInput{Title: "Milk", Schedule: noDate(), Policy: schedule.AutoDiscard})
	require.NoError(t, err)
	assert.Equal(t, schedule.StaysUntilHandled, got.Policy, "however often auto-discard is sent")
	got, err = f.svc.Update(ctx, dated.ID, service.TaskInput{Title: "Milk", Schedule: onDay(9)})
	require.NoError(t, err)
	assert.Equal(t, schedule.StaysUntilHandled, got.Policy, "given a date, the stored policy")
	got, err = f.svc.Update(ctx, dated.ID, service.TaskInput{Title: "Milk", Schedule: onDay(10), Policy: schedule.AutoDiscard})
	require.NoError(t, err)
	assert.Equal(t, schedule.AutoDiscard, got.Policy, "given a date, the policy sent")
}

// A change of policy applies at once: an occurrence left on the list past
// its day disappears when its task is switched to auto-discard.
func TestAPolicyChangeAppliesAtOnce(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.createWith(t, ctx, service.TaskInput{Title: "Bins", Schedule: weekly(time.Monday), Policy: schedule.StaysUntilHandled})
	first := f.openOf(t, ctx, task.ID)
	f.clock.Advance(48 * time.Hour) // Tuesday 8th
	assert.Equal(t, []string{"Bins"}, titles(f.now(t, ctx).StillOpen))
	assert.Equal(t, first.ID, f.openOf(t, ctx, task.ID).ID, "it stays")

	_, err := f.svc.Update(ctx, task.ID, service.TaskInput{Title: "Bins", Schedule: weekly(time.Monday), Policy: schedule.AutoDiscard})
	require.NoError(t, err)
	gone := f.repo.occurrences[first.ID]
	assert.Equal(t, schedule.Expired, gone.State)
	assert.Equal(t, day(7), gone.ActedOn, "recorded on its own day")
	assert.Nil(t, gone.ActedBy, "by nobody, though a member saved the change")
	assert.Equal(t, day(14), f.openOf(t, ctx, task.ID).Due)
	assert.Empty(t, f.now(t, ctx).StillOpen)
}

// Now brings the household up to date itself, without waiting for the job,
// and tells the household's screens once.
func TestNowBringsTheHouseholdUpToDate(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "Feed the cat", daily())
	once := f.createWith(t, ctx, service.TaskInput{Title: "Milk", Schedule: onDay(6), Policy: schedule.AutoDiscard})
	published := len(f.pub.msgs)

	f.clock.Advance(3 * 24 * time.Hour) // Wednesday 9th
	now := f.now(t, ctx)
	assert.Equal(t, []string{"Feed the cat"}, titles(now.DueToday))
	assert.Equal(t, day(9), now.DueToday[0].Due)
	assert.Equal(t, map[schedule.Date]schedule.State{
		day(6): schedule.Expired, day(7): schedule.Expired, day(8): schedule.Expired, day(9): schedule.Open,
	}, f.statesOf(task.ID))
	assert.Equal(t, map[schedule.Date]schedule.State{day(6): schedule.Expired}, f.statesOf(once.ID), "nothing follows a one-off")
	require.Len(t, f.pub.msgs, published+1)
	assert.Equal(t, events.TypeTasksChanged, f.pub.msgs[published].Type)

	f.now(t, ctx)
	assert.Len(t, f.pub.msgs, published+1, "nothing changed the second time")
	assert.NotContains(t, f.logs.Text(), "Feed the cat", "no title in the logs")
}

// The job's run is logged once, without titles; one household's failure is
// logged at Error and does not stop the others.
func TestTheJobRunsEachDueHousehold(t *testing.T) {
	f, ctx := newTasksFixture(t)
	hh := mustHousehold(t, ctx)
	task := f.create(t, ctx, "Feed the cat", daily())
	f.clock.Advance(24 * time.Hour)

	broken := uuid.New()
	households := &rollHouseholds{oneHousehold: oneHousehold{timeZone: "Pacific/Auckland"}, broken: broken, next: map[uuid.UUID]time.Time{}}
	f.svc.Households = households
	f.svc.IdentityTx = lockedTx{&sync.Mutex{}}
	f.svc.RollForward = dueHouseholds{ids: []uuid.UUID{broken, hh}}
	job := service.RollForwarder{Tasks: f.svc, Interval: time.Minute}
	job.RunOnce(observability.WithLogger(t.Context(), observability.FromContext(ctx)))

	assert.Equal(t, schedule.Open, f.statesOf(task.ID)[day(7)])
	assert.Equal(t, schedule.Expired, f.statesOf(task.ID)[day(6)])
	assert.True(t, time.Date(2026, 12, 7, 11, 0, 0, 0, time.UTC).Equal(households.next[hh]), "Tuesday 8th starts at midnight in Auckland: %s", households.next[hh])
	failed := f.logs.One("bringing a household's tasks up to date failed")
	assert.Equal(t, broken.String(), failed.Str(observability.KeyHouseholdID))
	summary := f.logs.One("tasks rolled forward")
	assert.Equal(t, "INFO", summary.Level)
	assert.InDelta(t, 1, summary.Attrs["households"], 0)
	assert.InDelta(t, 1, summary.Attrs["households_failed"], 0)
	assert.InDelta(t, 1, summary.Attrs["tasks"], 0)
	assert.Contains(t, summary.Attrs, "duration_ms")
	assert.NotContains(t, f.logs.Text(), "Feed the cat")

	// Finding the households fails: the run is logged at Error.
	f.svc.RollForward = dueHouseholds{err: errors.New("the database is gone")}
	job.RunOnce(observability.WithLogger(t.Context(), observability.FromContext(ctx)))
	assert.Equal(t, "ERROR", f.logs.One("rolling tasks forward failed").Level)

	_, err := (&service.TaskService{}).RollForwardDue(t.Context())
	assert.Error(t, err, "a service built without the job's repositories")
}

func TestRollForwardJobMetricsKeepCompletedOutcomes(t *testing.T) {
	f, ctx := newTasksFixture(t)
	handled := mustHousehold(t, ctx)
	busy, broken, interrupted := uuid.New(), uuid.New(), uuid.New()
	f.svc.Households = &rollHouseholds{
		oneHousehold: oneHousehold{timeZone: "Pacific/Auckland"}, broken: broken, next: map[uuid.UUID]time.Time{},
	}
	f.svc.IdentityTx = inline{}
	f.svc.RollForwardLock = rollJobLock(func(ctx context.Context, fn func(context.Context) error) error {
		id, _ := tenant.From(ctx)
		if id == busy {
			return store.ErrTasksBusy
		}
		return fn(ctx)
	})
	reg := prometheus.NewPedanticRegistry()
	current := time.Time{}
	job := service.RollForwarder{Tasks: f.svc, Metrics: observability.NewRollForwardMetrics(reg), Now: func() time.Time {
		current = current.Add(250 * time.Millisecond)
		return current
	}}
	scrape := func(count uint64, outcomes map[string]float64) {
		t.Helper()
		families, err := reg.Gather()
		require.NoError(t, err)
		require.Len(t, families, 2)
		assert.Equal(t, "homeganizr_roll_forward_households_total", families[0].GetName())
		require.Len(t, families[0].Metric, 3)
		got := make(map[string]float64)
		for _, m := range families[0].Metric {
			require.Len(t, m.Label, 1)
			require.NotNil(t, m.Counter)
			assert.Equal(t, "outcome", m.Label[0].GetName())
			got[m.Label[0].GetValue()] = m.Counter.GetValue()
		}
		assert.Equal(t, outcomes, got)

		assert.Equal(t, "homeganizr_roll_forward_run_duration_seconds", families[1].GetName())
		require.Len(t, families[1].Metric, 1)
		metric := families[1].Metric[0]
		require.Empty(t, metric.Label)
		require.NotNil(t, metric.Histogram)
		assert.Equal(t, count, metric.Histogram.GetSampleCount())
		assert.Equal(t, float64(count)*0.25, metric.Histogram.GetSampleSum())
		var bounds []float64
		for _, bucket := range metric.Histogram.Bucket {
			bounds = append(bounds, bucket.GetUpperBound())
		}
		assert.Equal(t, []float64{0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2, 5, 10, 30, 60, 120}, bounds)
	}
	zero := map[string]float64{"handled": 0, "busy": 0, "failed": 0}
	scrape(0, zero)
	f.svc.RollForward = dueHouseholds{}
	job.RunOnce(ctx)
	scrape(1, zero)

	batch := make([]uuid.UUID, store.RollForwardBatch)
	batch[0], batch[1], batch[2] = handled, busy, broken
	for i := 3; i < len(batch); i++ {
		batch[i] = busy
	}
	f.svc.RollForward = &rollJobBatches{first: batch}
	job.RunOnce(ctx)
	scrape(2, map[string]float64{"handled": 1, "busy": 1, "failed": 1})
	assert.Equal(t, "ERROR", f.logs.One("rolling tasks forward failed").Level)

	canceling, cancel := context.WithCancel(ctx)
	defer cancel()
	f.svc.RollForwardLock = rollJobLock(func(ctx context.Context, fn func(context.Context) error) error {
		if id, _ := tenant.From(ctx); id == interrupted {
			cancel()
			return store.ErrTasksBusy
		}
		return fn(ctx)
	})
	f.svc.RollForward = dueHouseholds{ids: []uuid.UUID{handled, interrupted}}
	job.RunOnce(canceling)
	scrape(3, map[string]float64{"handled": 2, "busy": 1, "failed": 1})
}

type rollJobLock func(context.Context, func(context.Context) error) error

func (lock rollJobLock) Hold(ctx context.Context, fn func(context.Context) error) error {
	return lock(ctx, fn)
}

type rollJobBatches struct {
	first []uuid.UUID
}

func (b *rollJobBatches) Due(context.Context) ([]uuid.UUID, error) {
	if b.first == nil {
		return nil, errors.New("the next batch could not be read")
	}
	first := b.first
	b.first = nil
	return first, nil
}

// rollHouseholds is the fixture's household, a broken one, and when each is
// next due.
type rollHouseholds struct {
	oneHousehold
	broken uuid.UUID
	mu     sync.Mutex
	next   map[uuid.UUID]time.Time
	// afterGet, when set, runs once a visit has read the household: the
	// owner's change of time zone can come then.
	afterGet func()
}

func (h *rollHouseholds) Get(ctx context.Context) (store.Household, error) {
	if id, _ := tenant.From(ctx); id == h.broken {
		return store.Household{}, errors.New("the household cannot be read")
	}
	got, err := h.oneHousehold.Get(ctx)
	if h.afterGet != nil {
		h.afterGet()
	}
	return got, err
}

func (h *rollHouseholds) SetRollForwardAt(ctx context.Context, at time.Time, zone string) (bool, error) {
	if h.timeZone != zone {
		return false, nil
	}
	return true, h.DeferRollForwardAt(ctx, at)
}

func (h *rollHouseholds) DeferRollForwardAt(ctx context.Context, at time.Time) error {
	id, _ := tenant.From(ctx)
	h.mu.Lock()
	defer h.mu.Unlock()
	h.next[id] = at
	return nil
}

type dueHouseholds struct {
	ids []uuid.UUID
	err error
}

func (d dueHouseholds) Due(context.Context) ([]uuid.UUID, error) { return d.ids, d.err }

func (h *rollHouseholds) SetTimeZone(context.Context, string) error {
	return errors.New("not in this test")
}

func (h *rollHouseholds) MoveRollForwardAt(context.Context, time.Time, string) (bool, error) {
	return false, errors.New("not in this test")
}

// A visit that read the household's time zone before the owner changed it
// does not write its next visit: it was worked out for the old zone, and the
// household stays due.
func TestAVisitWorkedOutForTheOldTimeZoneWritesNothing(t *testing.T) {
	f, ctx := newTasksFixture(t)
	hh := mustHousehold(t, ctx)
	f.create(t, ctx, "Feed the cat", daily())
	f.clock.Advance(24 * time.Hour)

	households := &rollHouseholds{oneHousehold: oneHousehold{timeZone: "Pacific/Auckland"}, next: map[uuid.UUID]time.Time{}}
	due := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)
	households.next[hh] = due
	f.svc.Households = households
	f.svc.IdentityTx = lockedTx{&sync.Mutex{}}
	f.svc.RollForward = dueHouseholds{ids: []uuid.UUID{hh}}
	changed := false
	households.afterGet = func() {
		if !changed {
			changed = true
			households.timeZone = "Asia/Tokyo" // the owner's change, just after the read
		}
	}
	job := service.RollForwarder{Tasks: f.svc, Interval: time.Minute}
	job.RunOnce(observability.WithLogger(t.Context(), observability.FromContext(ctx)))

	assert.True(t, due.Equal(households.next[hh]), "the stale value was not written: %s", households.next[hh])
	assert.Len(t, f.logs.Find("next roll forward not recorded: the time zone changed meanwhile"), 1)

	// The next visit reads the new zone and records its day start.
	job.RunOnce(observability.WithLogger(t.Context(), observability.FromContext(ctx)))
	assert.True(t, households.next[hh].After(due))
}
