package service

import (
	"context"
	"errors"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// A panic in a background job ends one turn of it: the value reaches no log
// line and later turns run. Without the recovery the test process ends.

const jobPanicMarker = "SECRET-HOUSEHOLD-TITLE"

type passTx struct{}

func (passTx) Do(ctx context.Context, fn func(context.Context) error) error { return fn(ctx) }
func (passTx) DoSnapshot(ctx context.Context, fn func(context.Context) error) error {
	return fn(ctx)
}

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

func (p *panickingSessions) DeleteExpired(context.Context) (int64, error) { return 0, p.call() }

type panickingDue struct{ firstPanics }

func (p *panickingDue) Due(context.Context) ([]uuid.UUID, error) { return nil, p.call() }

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
	accounts := NewAccountService(AccountDeps{Sessions: sessions, IdentityTx: passTx{}, Now: time.Now}, AccountConfig{SweepInterval: time.Millisecond})
	runJob(t, Sweeper{Accounts: accounts, Interval: time.Millisecond}.Run, &sessions.calls)
}

func TestAPanicInARollForwardRunLeavesLaterRunsRunning(t *testing.T) {
	due := &panickingDue{}
	tasks := &TaskService{IdentityTx: passTx{}, RollForward: due}
	runJob(t, RollForwarder{Tasks: tasks, Interval: time.Millisecond}.Run, &due.calls)
}

type twoDue struct{}

func (twoDue) Due(context.Context) ([]uuid.UUID, error) {
	return []uuid.UUID{uuid.New(), uuid.New()}, nil
}

// panickingLock panics for the first household and finds the next one busy.
type panickingLock struct{ calls atomic.Int32 }

func (l *panickingLock) Hold(context.Context, func(context.Context) error) error {
	if l.calls.Add(1) == 1 {
		panic(jobPanicMarker)
	}
	return store.ErrTasksBusy
}

type deferring struct {
	store.HouseholdRepository
	deferred atomic.Int32
}

func (d *deferring) DeferRollForwardAt(context.Context, time.Time) error {
	d.deferred.Add(1)
	return nil
}

func TestAPanicForOneHouseholdLeavesTheOthersVisited(t *testing.T) {
	households := &deferring{}
	tasks := &TaskService{
		IdentityTx: passTx{}, RollForward: twoDue{}, RollForwardLock: &panickingLock{},
		Tx: passTx{}, Households: households, Now: time.Now,
	}
	ctx, logs := logtest.Context(t, t.Context())
	sum, err := tasks.RollForwardDue(ctx)
	require.NoError(t, err)
	assert.Equal(t, RollForwardSummary{Failed: 1, Busy: 1}, sum)
	assert.Equal(t, int32(1), households.deferred.Load(), "the one that panicked is put off")
	assert.NotContains(t, logs.Text(), jobPanicMarker)
}

func TestAPanicInADeliveryJobLeavesTheWorkerAndItsQueue(t *testing.T) {
	ctx, logs := logtest.Context(t, t.Context())
	ctx, cancel := context.WithCancel(ctx)
	queue := NewConfirmations(ctx, nil, sendNothing{}, "")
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
			slot, err = queue.reserveMail()
			return err == nil
		}, 5*time.Second, time.Millisecond)
		slot.send(mailJob{run: func(context.Context) {
			defer func() { ran <- struct{}{} }()
			panic(jobPanicMarker)
		}})
		select {
		case <-ran:
		case <-time.After(5 * time.Second):
			t.Fatal("the worker ran no more jobs")
		}
	}
	cancel()
	<-done
	assert.NotContains(t, logs.Text(), jobPanicMarker)
}

type sendNothing struct{}

func (sendNothing) Send(context.Context, mail.Message) error { return nil }
