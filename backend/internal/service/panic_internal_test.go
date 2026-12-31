package service

import (
	"context"
	"errors"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// A panic in a background job ends one turn of it: the value reaches no log
// line and later turns run. Without the recovery the test process ends.

const jobPanicMarker = "SECRET-HOUSEHOLD-TITLE"

// firstPanics panics the first time it is asked and fails afterwards.
type firstPanics struct{ calls atomic.Int32 }

func (f *firstPanics) call() error {
	if f.calls.Add(1) == 1 {
		panic(jobPanicMarker)
	}
	return errors.New("unavailable")
}

type panickingSessions struct {
	store.SessionRepository
	firstPanics
}

func (p *panickingSessions) DeleteExpired(context.Context, time.Time, int) (int64, error) {
	return 0, p.call()
}

type panickingDue struct {
	store.HouseholdRepository
	firstPanics
}

func (p *panickingDue) RollForwardIsDue(context.Context, time.Time) (bool, error) {
	return false, p.call()
}

// runJob runs a job until calls reaches two, and returns the log.
func runJob(t *testing.T, run func(context.Context), calls *atomic.Int32) *logtest.Recorder {
	t.Helper()
	ctx, logs := logtest.Context(t, t.Context())
	ctx, cancel := context.WithCancel(ctx)
	done := make(chan struct{})
	go func() {
		defer close(done)
		run(ctx)
	}()
	require.Eventually(t, func() bool { return calls.Load() >= 2 }, 5*time.Second, time.Millisecond)
	cancel()
	<-done
	require.Len(t, logs.Find("panic in handler"), 1)
	assert.NotContains(t, logs.Text(), jobPanicMarker)
	return logs
}

func TestAPanicInASweepLeavesLaterSweepsRunning(t *testing.T) {
	sessions := &panickingSessions{}
	accounts := NewAccountService(AccountDeps{TwoStep: noTwoStep{}, Sessions: sessions, Tx: direct{}, Now: time.Now}, AccountConfig{})
	runJob(t, Sweeper{Accounts: accounts, Interval: time.Millisecond}.Run, &sessions.calls)
}

func TestAPanicInARollForwardRunLeavesLaterRunsRunning(t *testing.T) {
	due := &panickingDue{}
	tasks := &TaskService{Tx: direct{}, Households: due, Now: time.Now}
	runJob(t, RollForwarder{Tasks: tasks, Interval: time.Millisecond}.Run, &due.calls)
}

// panickingWalk is due, panics when the walk reads the household, and records
// when it was put off to.
type panickingWalk struct {
	store.HouseholdRepository
	putOff time.Time
}

func (*panickingWalk) RollForwardIsDue(context.Context, time.Time) (bool, error) { return true, nil }

func (*panickingWalk) Get(context.Context) (store.Household, error) { panic(jobPanicMarker) }

func (p *panickingWalk) PutOffRollForward(_ context.Context, at time.Time) error {
	p.putOff = at
	return nil
}

func TestAPanicInAWalkPutsTheTasksOff(t *testing.T) {
	household := &panickingWalk{}
	now := time.Date(2026, 12, 6, 0, 0, 0, 0, time.UTC)
	tasks := &TaskService{Tx: direct{}, Households: household, Now: func() time.Time { return now }}
	ctx, logs := logtest.Context(t, t.Context())
	due, _, err := tasks.RollForwardDue(ctx)
	require.ErrorIs(t, err, errRollPanicked)
	assert.True(t, due)
	assert.Equal(t, now.Add(rollForwardBackoff), household.putOff)
	assert.NotContains(t, logs.Text(), jobPanicMarker)
	release, err := tasks.walks.acquire(ctx, time.Second)
	require.NoError(t, err, "its turn ended with it")
	release()
}

func TestAPanicInADeliveryJobLeavesTheQueueRunning(t *testing.T) {
	ctx, logs := logtest.Context(t, t.Context())
	ctx, cancel := context.WithCancel(ctx)
	queue := NewMailQueue(ctx, sendNothing{})
	done := make(chan struct{})
	go func() {
		defer close(done)
		queue.Run(ctx)
	}()
	ran := make(chan struct{})
	// More jobs than the queue holds: a slot kept by a panic would run out.
	for range mailQueueCapacity + 1 {
		var slot *mailSlot
		require.Eventually(t, func() bool {
			var err error
			slot, err = queue.reserve()
			return err == nil
		}, 5*time.Second, time.Millisecond)
		slot.send(mailJob{run: func(context.Context) {
			defer func() { ran <- struct{}{} }()
			panic(jobPanicMarker)
		}})
		select {
		case <-ran:
		case <-time.After(5 * time.Second):
			t.Fatal("the queue ran no more jobs")
		}
	}
	cancel()
	<-done
	assert.NotContains(t, logs.Text(), jobPanicMarker)
}

type sendNothing struct{}

func (sendNothing) Send(context.Context, mail.Message) error { return nil }
