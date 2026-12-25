package service_test

import (
	"context"
	"errors"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// turning is the fixture's household as the job sees it: due at next.
type turning struct {
	oneHousehold
	mu   sync.Mutex
	next time.Time
	// broken, when set, is the error reading the household gives.
	broken error
	// afterGet, when set, runs once a walk has read the household: the owner's
	// change of time zone can come then.
	afterGet func()
}

func (h *turning) RollForwardIsDue(_ context.Context, now time.Time) (bool, error) {
	return !h.next.After(now), nil
}

func (h *turning) Get(ctx context.Context) (store.Household, error) {
	if h.broken != nil {
		return store.Household{}, h.broken
	}
	got, err := h.oneHousehold.Get(ctx)
	if h.afterGet != nil {
		h.afterGet()
	}
	return got, err
}

func (h *turning) SetRollForwardAt(ctx context.Context, at time.Time, zone string) (bool, error) {
	if h.timeZone != zone {
		return false, nil
	}
	return true, h.PutOffRollForward(ctx, at)
}

func (h *turning) PutOffRollForward(_ context.Context, at time.Time) error {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.next = at
	return nil
}

// withTurn gives the fixture's service a household that is due.
func (f tasksFixture) withTurn() *turning {
	h := &turning{oneHousehold: oneHousehold{timeZone: "Pacific/Auckland"}}
	f.svc.Households = h
	return h
}

func (f tasksFixture) runJob(t *testing.T, ctx context.Context) (due bool, tasks int, err error) {
	t.Helper()
	return f.svc.RollForwardDue(observability.WithLogger(t.Context(), observability.FromContext(ctx))) //nolint:contextcheck // the job runs as itself, not as the member
}

// One task that cannot be brought up to date does not stop the others: the
// household is put off rather than moved to its next day, and Now leaves that
// task's stale occurrence out (logged at Error) instead of failing or showing
// it.
func TestOneTaskThatFailsDoesNotStopTheOthers(t *testing.T) {
	f, ctx := newTasksFixture(t)
	h := f.withTurn()
	tasks := []store.Task{f.create(t, ctx, "a", daily()), f.create(t, ctx, "b", daily()), f.create(t, ctx, "c", daily())}
	f.clock.Advance(24 * time.Hour) // Monday 7th
	h.next = f.clock.Now().Add(-time.Minute)
	f.svc.Tasks = failingTask{f.repo, tasks[1].ID}

	due, changed, err := f.runJob(t, ctx)
	require.Error(t, err)
	assert.True(t, due)
	assert.Equal(t, 2, changed, "the first and the last")
	for _, i := range []int{0, 2} {
		assert.Equal(t, schedule.Expired, f.statesOf(tasks[i].ID)[day(6)])
		assert.Equal(t, schedule.Open, f.statesOf(tasks[i].ID)[day(7)])
	}
	assert.Equal(t, map[schedule.Date]schedule.State{day(6): schedule.Open}, f.statesOf(tasks[1].ID), "left as it was")
	assert.True(t, f.clock.Now().Add(5*time.Minute).Equal(h.next), "put off, not moved to its next day")
	failed := f.logs.One("bringing a task up to date failed")
	assert.Equal(t, tasks[1].ID.String(), failed.Str(observability.KeyTaskID))

	now := f.now(t, ctx)
	assert.Equal(t, []string{"a", "c"}, titles(now.DueToday))
	assert.Empty(t, now.StillOpen, "never shown stale")
	left := f.logs.One("occurrence left out: its task could not be brought up to date")
	assert.Equal(t, "ERROR", left.Level)
	assert.Equal(t, tasks[1].ID.String(), left.Str(observability.KeyTaskID))
}

// failingTask is the tasks repository, except that one task's row cannot be
// taken.
type failingTask struct {
	*memTasks
	bad uuid.UUID
}

func (f failingTask) GetForUpdate(ctx context.Context, id uuid.UUID) (store.Task, error) {
	if id == f.bad {
		return store.Task{}, errors.New("the row cannot be read")
	}
	return f.memTasks.GetForUpdate(ctx, id)
}

// heldWalk makes the next walk stop when it has the task's row, until release
// is called, and says when it is there. rows counts the task rows taken. The
// transactions of the fixture wait for one another; these do not, as in the
// database.
func (f tasksFixture) heldWalk() (reached <-chan struct{}, release func(), rows *int) {
	there, let := make(chan struct{}), make(chan struct{})
	taken := 0
	f.repo.waited = func() {
		taken++
		if taken == 1 {
			close(there)
			f.repo.mu.Unlock()
			<-let
			f.repo.mu.Lock()
		}
	}
	return there, sync.OnceFunc(func() { close(let) }), &taken
}

// Callers that arrive while the tasks are being walked wait for that walk
// and find nothing left to do, rather than walking them again; Now stays
// cheap when nothing is due: no lock, no write.
func TestConcurrentWalksCollapseIntoOne(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "Feed the cat", daily())
	reached, release, rows := f.heldWalk()
	defer release()
	f.now(t, ctx)
	assert.Zero(t, *rows, "nothing due: no task row is taken")

	f.clock.Advance(24 * time.Hour)
	published := len(f.pub.msgs)
	first := make(chan error, 1)
	go func() { _, err := f.svc.GetNow(ctx); first <- err }()
	<-reached // the first walk holds the task
	second := make(chan error, 1)
	go func() { _, err := f.svc.GetNow(ctx); second <- err }()
	time.Sleep(50 * time.Millisecond) // the second is waiting for its turn
	release()
	require.NoError(t, <-first)
	require.NoError(t, <-second)
	assert.Equal(t, 1, *rows, "the task's row was taken once: the second walk found nothing to do")
	assert.Equal(t, map[schedule.Date]schedule.State{day(6): schedule.Expired, day(7): schedule.Open}, f.statesOf(task.ID))
	assert.Len(t, f.pub.msgs, published+1, "told once")
}

// A caller that waits longer than the bound for another walk is told the
// tasks are busy. For the job that is no failure: the household is not put
// off.
func TestAWalkWaitedForTooLongIsBusy(t *testing.T) {
	f, ctx := newTasksFixture(t)
	h := f.withTurn()
	f.create(t, ctx, "Feed the cat", daily())
	f.clock.Advance(24 * time.Hour)
	since := f.clock.Now().Add(-time.Minute)
	h.next = since
	reached, release, _ := f.heldWalk()
	defer release()
	first := make(chan error, 1)
	go func() { _, err := f.svc.GetNow(ctx); first <- err }()
	<-reached

	var wg sync.WaitGroup
	var nowErr error
	wg.Go(func() { _, nowErr = f.svc.GetNow(ctx) })
	wg.Go(func() {
		service.RollForwarder{Tasks: f.svc}.RunOnce(observability.WithLogger(t.Context(), observability.FromContext(ctx))) //nolint:contextcheck // the job runs as itself, not as the member
	})
	wg.Wait()
	release()
	require.NoError(t, <-first)
	assert.ErrorIs(t, nowErr, service.ErrTasksBusy)
	assert.True(t, since.Equal(h.next), "not put off: still due")
	assert.Len(t, f.logs.Find("tasks not rolled forward: another caller is doing it"), 1)
	assert.Empty(t, f.logs.Find("rolling tasks forward failed"))

	// Once it is free, the job finds the walk done and records the next day.
	due, changed, err := f.runJob(t, ctx)
	require.NoError(t, err)
	assert.True(t, due)
	assert.Zero(t, changed)
	assert.True(t, h.next.After(f.clock.Now()))
}

// An undo is refused when the occurrence it would take back has itself been
// overtaken by a new day: only a window longer than a day reaches it.
func TestAnUndoIsRefusedOnceTheNextOccurrenceIsOvertaken(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.svc.UndoWindow = 48 * time.Hour
	task := f.create(t, ctx, "Feed the cat", daily())
	first := f.openOf(t, ctx, task.ID)
	next, err := f.svc.Complete(ctx, first.ID)
	require.NoError(t, err)
	assert.Equal(t, day(7), next.Date)
	f.clock.Advance(47 * time.Hour) // Tuesday 8th: the 7th has passed

	assert.ErrorIs(t, f.svc.Undo(ctx, first.ID), service.ErrCannotUndo)
	assert.Equal(t, schedule.Done, f.repo.occurrences[first.ID].State, "nothing changed")
	assert.Equal(t, day(7), f.openOf(t, ctx, task.ID).Due)
}
