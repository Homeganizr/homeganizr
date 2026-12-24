package service_test

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"slices"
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
	"github.com/homeganizr/homeganizr/backend/internal/tenant"
)

// board is many households and when each is next due, answering the job as
// the database would: the households due by the clock, soonest first, at
// most store.RollForwardBatch. Households in broken cannot be read; those in
// stuck cannot be put off either.
type board struct {
	oneHousehold
	clock  func() time.Time
	mu     sync.Mutex
	next   map[uuid.UUID]time.Time
	broken map[uuid.UUID]bool
	stuck  map[uuid.UUID]bool
	asked  int               // calls to Due
	read   map[uuid.UUID]int // calls to Get, by household: its visits
	// hold, when set, blocks Hold until it is closed (once).
	hold chan struct{}
	held chan struct{}
	// busy is how many Holds to come find another instance holding the lock.
	busy int
}

func newBoard(clock func() time.Time) *board {
	return &board{
		oneHousehold: oneHousehold{timeZone: "Pacific/Auckland"}, clock: clock,
		next: map[uuid.UUID]time.Time{}, broken: map[uuid.UUID]bool{}, stuck: map[uuid.UUID]bool{},
		read: map[uuid.UUID]int{},
	}
}

// add makes n households due at the clock minus age, each a microsecond
// apart, and returns them.
func (b *board) add(n int, age time.Duration) []uuid.UUID {
	b.mu.Lock()
	defer b.mu.Unlock()
	ids := make([]uuid.UUID, n)
	for i := range ids {
		ids[i] = uuid.New()
		b.next[ids[i]] = b.clock().Add(-age + time.Duration(i)*time.Microsecond)
	}
	return ids
}

func (b *board) Due(context.Context) ([]uuid.UUID, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.asked++
	var due []uuid.UUID
	for id, at := range b.next {
		if !at.After(b.clock()) {
			due = append(due, id)
		}
	}
	slices.SortFunc(due, func(x, y uuid.UUID) int {
		return cmp.Or(b.next[x].Compare(b.next[y]), slices.Compare(x[:], y[:]))
	})
	return due[:min(len(due), store.RollForwardBatch)], nil
}

func (b *board) Get(ctx context.Context) (store.Household, error) {
	id, _ := tenant.From(ctx)
	b.mu.Lock()
	broken := b.broken[id]
	b.read[id]++
	b.mu.Unlock()
	if broken {
		return store.Household{}, errors.New("the household cannot be read")
	}
	return b.oneHousehold.Get(ctx)
}

func (b *board) SetRollForwardAt(ctx context.Context, at time.Time, zone string) (bool, error) {
	if b.timeZone != zone {
		return false, nil
	}
	return true, b.DeferRollForwardAt(ctx, at)
}

func (b *board) DeferRollForwardAt(ctx context.Context, at time.Time) error {
	id, _ := tenant.From(ctx)
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.stuck[id] {
		return errors.New("the household cannot be written")
	}
	if at.After(b.next[id]) {
		b.next[id] = at
	}
	return nil
}

// Hold is the households' roll-forward lock across instances.
func (b *board) Hold(ctx context.Context, fn func(context.Context) error) error {
	b.mu.Lock()
	hold, held := b.hold, b.held
	b.hold = nil
	busy := b.busy > 0
	if busy {
		b.busy--
	}
	b.mu.Unlock()
	if busy {
		return store.ErrTasksBusy // another instance kept it past the bound
	}
	if hold != nil {
		close(held)
		<-hold
	}
	return fn(ctx)
}

func (b *board) nextOf(id uuid.UUID) time.Time {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.next[id]
}

// withBoard gives the fixture's service the board as its households and
// its job's source.
func (f tasksFixture) withBoard() *board {
	b := newBoard(f.clock.Now)
	f.svc.Households = b
	f.svc.IdentityTx = inline{}
	f.svc.RollForward = b
	f.svc.RollForwardLock = b
	return b
}

func (f tasksFixture) runJob(t *testing.T, ctx context.Context) service.RollForwardSummary {
	t.Helper()
	sum, err := f.svc.RollForwardDue(observability.WithLogger(t.Context(), observability.FromContext(ctx))) //nolint:contextcheck // the job runs as itself, not as the member

	require.NoError(t, err)
	return sum
}

// More households than one batch are all visited in one run.
func TestTheJobTakesBatchesUntilNoneIsDue(t *testing.T) {
	f, ctx := newTasksFixture(t)
	b := f.withBoard()
	ids := b.add(2*store.RollForwardBatch+500, time.Hour)

	sum := f.runJob(t, ctx)
	assert.Equal(t, len(ids), sum.Households)
	assert.Zero(t, sum.Failed)
	for _, id := range ids {
		assert.True(t, b.nextOf(id).After(f.clock.Now()), "every household moved to its next day")
	}
	assert.Equal(t, 3, b.asked, "two full batches, then a smaller one ends the run")
	due, err := b.Due(t.Context())
	require.NoError(t, err)
	assert.Empty(t, due)
}

// Households whose visit fails are put off a little, so a full batch of them
// does not keep the households behind them waiting, and the run ends.
func TestFailingHouseholdsArePutOffAndDoNotStarveTheOthers(t *testing.T) {
	f, ctx := newTasksFixture(t)
	b := f.withBoard()
	failing := b.add(store.RollForwardBatch, 2*time.Hour)
	for _, id := range failing {
		b.broken[id] = true
	}
	healthy := b.add(1, time.Hour)[0]

	sum := f.runJob(t, ctx)
	assert.Equal(t, store.RollForwardBatch, sum.Failed)
	assert.Equal(t, 1, sum.Households, "the household behind them is visited in the same run")
	assert.True(t, b.nextOf(healthy).After(f.clock.Now()))
	for _, id := range failing {
		assert.True(t, f.clock.Now().Add(5*time.Minute).Equal(b.nextOf(id)), "put off by five minutes")
	}
	assert.Equal(t, 2, b.asked, "no loop over the failing ones")
	assert.Len(t, f.logs.Find("bringing a household's tasks up to date failed"), store.RollForwardBatch)

	// A household that can be neither visited nor put off stays due, and
	// is not visited twice in one run.
	stuck := b.add(1, time.Hour)[0]
	b.broken[stuck], b.stuck[stuck] = true, true
	b.asked = 0
	sum = f.runJob(t, ctx)
	assert.Equal(t, 1, sum.Failed)
	assert.Equal(t, 1, b.asked, "a batch smaller than the limit ends the run")
	assert.Len(t, f.logs.Find("putting off a household's next visit failed"), 1)

	// A whole batch of them: each is visited once, then the run ends, as the
	// next batch holds nothing new.
	putOffFailed := len(f.logs.Find("putting off a household's next visit failed"))
	for _, id := range b.add(store.RollForwardBatch, time.Hour) {
		b.broken[id], b.stuck[id] = true, true
	}
	b.asked, b.read = 0, map[uuid.UUID]int{}
	sum = f.runJob(t, ctx)
	assert.Equal(t, store.RollForwardBatch, sum.Failed)
	assert.Equal(t, 2, b.asked, "the second batch holds nothing new: the run ends")
	assert.Len(t, b.read, store.RollForwardBatch)
	for id, n := range b.read {
		assert.Equal(t, 1, n, "%s visited once", id)
	}
	assert.Len(t, f.logs.Find("putting off a household's next visit failed"), putOffFailed+store.RollForwardBatch)
}

// When another instance holds a household past the bound, Now is told the
// tasks are busy and the job passes the household over: not failed, not put
// off, still due.
func TestAHouseholdAnotherInstanceHoldsIsBusy(t *testing.T) {
	f, ctx := newTasksFixture(t)
	b := f.withBoard()
	hh := mustHousehold(t, ctx)
	task := f.create(t, ctx, "Feed the cat", daily())
	f.clock.Advance(24 * time.Hour)
	due := f.clock.Now().Add(-time.Minute)
	b.next[hh], b.busy = due, 2

	_, err := f.svc.GetNow(ctx)
	assert.ErrorIs(t, err, service.ErrTasksBusy)
	sum := f.runJob(t, ctx)
	assert.Zero(t, sum.Failed, "passed over, not failed")
	assert.Zero(t, sum.Households)
	assert.True(t, due.Equal(b.nextOf(hh)), "not put off: still due")
	assert.Len(t, f.logs.Find("household passed over: another is bringing it up to date"), 1)
	assert.Empty(t, f.logs.Find("bringing a household's tasks up to date failed"))
	assert.Equal(t, map[schedule.Date]schedule.State{day(6): schedule.Open}, f.statesOf(task.ID), "nothing changed")

	// Once it is free, both bring it up to date.
	now, err := f.svc.GetNow(ctx)
	require.NoError(t, err)
	assert.Equal(t, []string{"Feed the cat"}, titles(now.DueToday))
}

// One task that cannot be brought up to date does not stop the rest of its
// household: the others are, the household is put off rather than moved to
// its next day, and Now leaves that task's stale occurrence out (logged at
// Error) instead of failing or showing it.
func TestOneTaskThatFailsDoesNotStopTheOthers(t *testing.T) {
	f, ctx := newTasksFixture(t)
	b := f.withBoard()
	hh := mustHousehold(t, ctx)
	tasks := []store.Task{f.create(t, ctx, "a", daily()), f.create(t, ctx, "b", daily()), f.create(t, ctx, "c", daily())}
	f.clock.Advance(24 * time.Hour) // Monday 7th
	b.next[hh] = f.clock.Now().Add(-time.Minute)
	f.svc.Tasks = failingTask{f.repo, tasks[1].ID}

	sum := f.runJob(t, ctx)
	assert.Equal(t, 1, sum.Failed)
	assert.Equal(t, 2, sum.Tasks, "the first and the last")
	for _, i := range []int{0, 2} {
		assert.Equal(t, schedule.Expired, f.statesOf(tasks[i].ID)[day(6)])
		assert.Equal(t, schedule.Open, f.statesOf(tasks[i].ID)[day(7)])
	}
	assert.Equal(t, map[schedule.Date]schedule.State{day(6): schedule.Open}, f.statesOf(tasks[1].ID), "left as it was")
	assert.True(t, f.clock.Now().Add(5*time.Minute).Equal(b.nextOf(hh)), "put off, not moved to its next day")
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

// When the connection the walk runs on is lost, the walk stops at the first
// task that says so and fails as a whole: one Error line, the household put
// off, and Now fails its read rather than leave out every task still due.
func TestALostConnectionStopsTheWalk(t *testing.T) {
	f, ctx := newTasksFixture(t)
	b := f.withBoard()
	hh := mustHousehold(t, ctx)
	tasks := []store.Task{f.create(t, ctx, "a", daily()), f.create(t, ctx, "b", daily()), f.create(t, ctx, "c", daily())}
	f.clock.Advance(24 * time.Hour) // Monday 7th
	b.next[hh] = f.clock.Now().Add(-time.Minute)
	lost := &lostConnection{memTasks: f.repo}
	f.svc.Tasks = lost

	sum := f.runJob(t, ctx)
	assert.Equal(t, 1, sum.Failed)
	assert.Zero(t, sum.Households)
	require.Len(t, lost.asked, 2, "nothing tried after the connection was lost")
	assert.Equal(t, 1, sum.Tasks)
	for _, task := range tasks {
		if task.ID == lost.asked[0] {
			assert.Equal(t, schedule.Expired, f.statesOf(task.ID)[day(6)], "the task before it was brought up to date")
			continue
		}
		assert.Equal(t, map[schedule.Date]schedule.State{day(6): schedule.Open}, f.statesOf(task.ID), "left as it was")
	}
	assert.Empty(t, f.logs.Find("bringing a task up to date failed"), "not one line per task")
	failed := f.logs.One("bringing a household's tasks up to date failed")
	assert.Equal(t, "ERROR", failed.Level)
	assert.True(t, f.clock.Now().Add(5*time.Minute).Equal(b.nextOf(hh)), "put off")

	_, err := f.svc.GetNow(ctx)
	require.ErrorIs(t, err, store.ErrConnectionLost, "Now fails its read")
	assert.Empty(t, f.logs.Find("occurrence left out: its task could not be brought up to date"))
}

// lostConnection is the tasks repository, except that from the second task
// it is asked for on, the connection is gone, as the transactor says it.
type lostConnection struct {
	*memTasks
	asked []uuid.UUID
}

func (l *lostConnection) GetForUpdate(ctx context.Context, id uuid.UUID) (store.Task, error) {
	l.asked = append(l.asked, id)
	if len(l.asked) > 1 {
		return store.Task{}, fmt.Errorf("begin transaction: %w", store.ErrConnectionLost)
	}
	return l.memTasks.GetForUpdate(ctx, id)
}

// Callers that arrive while the household is being walked wait for that
// walk and find nothing left to do, rather than walking it again; Now stays
// cheap when nothing is due: no lock, no write.
func TestConcurrentWalksOfAHouseholdCollapseIntoOne(t *testing.T) {
	f, ctx := newTasksFixture(t)
	b := f.withBoard()
	task := f.create(t, ctx, "Feed the cat", daily())
	f.now(t, ctx)
	rows := 0
	f.repo.waited = func() { rows++ }
	f.now(t, ctx)
	assert.Zero(t, rows, "nothing due: no task row is taken")

	f.clock.Advance(24 * time.Hour)
	published := len(f.pub.msgs)
	hold := make(chan struct{})
	b.hold, b.held = hold, make(chan struct{})
	first := make(chan error, 1)
	go func() { _, err := f.svc.GetNow(ctx); first <- err }()
	<-b.held // the first walk holds the household
	second := make(chan error, 1)
	go func() { _, err := f.svc.GetNow(ctx); second <- err }()
	time.Sleep(50 * time.Millisecond) // the second is waiting for its turn
	close(hold)
	require.NoError(t, <-first)
	require.NoError(t, <-second)
	assert.Equal(t, 1, rows, "the task's row was taken once: the second walk found nothing to do")
	assert.Equal(t, map[schedule.Date]schedule.State{day(6): schedule.Expired, day(7): schedule.Open}, f.statesOf(task.ID))
	assert.Len(t, f.pub.msgs, published+1, "told once")
}

// A caller that waits longer than the bound for another walk is told the
// tasks are busy; the job passes over a household being walked.
func TestAWalkWaitedForTooLongIsBusy(t *testing.T) {
	f, ctx := newTasksFixture(t)
	b := f.withBoard()
	hh := mustHousehold(t, ctx)
	f.create(t, ctx, "Feed the cat", daily())
	f.clock.Advance(24 * time.Hour)
	b.next[hh] = f.clock.Now().Add(-time.Minute)
	hold := make(chan struct{})
	b.hold, b.held = hold, make(chan struct{})
	first := make(chan error, 1)
	go func() { _, err := f.svc.GetNow(ctx); first <- err }()
	<-b.held

	var wg sync.WaitGroup
	var nowErr error
	var sum service.RollForwardSummary
	var jobErr error
	wg.Go(func() { _, nowErr = f.svc.GetNow(ctx) })
	wg.Go(func() {
		sum, jobErr = f.svc.RollForwardDue(observability.WithLogger(t.Context(), observability.FromContext(ctx))) //nolint:contextcheck // the job runs as itself, not as the member
	})
	wg.Wait()
	close(hold)
	require.NoError(t, <-first)
	assert.ErrorIs(t, nowErr, service.ErrTasksBusy)
	require.NoError(t, jobErr)
	assert.Zero(t, sum.Failed, "passed over, not failed")
	assert.Zero(t, sum.Households)
	assert.Empty(t, f.logs.Find("putting off a household's next visit failed"))
	assert.Len(t, f.logs.Find("household passed over: another is bringing it up to date"), 1)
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
	assert.Equal(t, day(7), next)
	f.clock.Advance(47 * time.Hour) // Tuesday 8th: the 7th has passed

	assert.ErrorIs(t, f.svc.Undo(ctx, first.ID), service.ErrCannotUndo)
	assert.Equal(t, schedule.Done, f.repo.occurrences[first.ID].State, "nothing changed")
	assert.Equal(t, day(7), f.openOf(t, ctx, task.ID).Due)
}

func (b *board) SetTimeZone(context.Context, string) error {
	return errors.New("not in this test")
}

func (b *board) MoveRollForwardAt(context.Context, time.Time, string) (bool, error) {
	return false, errors.New("not in this test")
}
