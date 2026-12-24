package service

import (
	"context"
	"testing"
	"testing/synctest"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/mail"
)

// stoppedQueue runs a queue that is already stopping, and closes done when it
// has returned.
func stoppedQueue(t *testing.T, queue *MailQueue) (done chan struct{}) {
	t.Helper()
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	done = make(chan struct{})
	go func() {
		defer close(done)
		queue.Run(ctx)
	}()
	return done
}

func returned(t *testing.T, done <-chan struct{}) {
	t.Helper()
	select {
	case <-done:
	case <-time.After(5 * time.Second):
		t.Fatal("the queue did not return")
	}
}

// A request that reserved its place before the queue stopped hands its job
// over afterwards: the queue waits for it and drops it, unsent.
func TestAStoppingQueueDropsAJobHandedOverLate(t *testing.T) {
	queue := NewMailQueue(t.Context(), sendNothing{})
	slot, err := queue.reserve()
	require.NoError(t, err)
	done := stoppedQueue(t, queue)
	select {
	case <-done:
		t.Fatal("the queue left a reserved place behind")
	case <-time.After(50 * time.Millisecond):
	}
	var sent, dropped bool
	slot.send(mailJob{
		run:  func(context.Context) { sent = true },
		drop: func(ctx context.Context) { dropped = ctx.Err() == nil },
	})
	returned(t, done)
	assert.True(t, dropped)
	assert.False(t, sent)
}

// One bound covers all the waiting jobs: a storage that hangs does not hold
// the shutdown once per job.
func TestAStoppingQueueIsBounded(t *testing.T) {
	queue := NewMailQueue(t.Context(), sendNothing{})
	queue.drainTimeout = 200 * time.Millisecond
	for range mailQueueCapacity - 1 {
		slot, err := queue.reserve()
		require.NoError(t, err)
		slot.send(mailJob{
			run:  func(context.Context) {},
			drop: func(ctx context.Context) { <-ctx.Done() },
		})
	}
	// And one place that is never used nor given back.
	_, err := queue.reserve()
	require.NoError(t, err)
	start := time.Now()
	returned(t, stoppedQueue(t, queue))
	assert.Less(t, time.Since(start), 2*time.Second)
}

// sendFunc is a mail sender made of one function.
type sendFunc func(context.Context, mail.Message) error

func (f sendFunc) Send(ctx context.Context, message mail.Message) error { return f(ctx, message) }

// neverAnswers is a mail server that takes the connection and then says
// nothing: a send ends only when its context does.
func neverAnswers(ctx context.Context, _ mail.Message) error {
	<-ctx.Done()
	return ctx.Err()
}

// runQueue runs a queue over sender until stop, which waits for it to end.
func runQueue(t *testing.T, sender MailSender) (queue *MailQueue, stop func()) {
	t.Helper()
	ctx, cancel := context.WithCancel(t.Context())
	queue = NewMailQueue(ctx, sender)
	done := make(chan struct{})
	go func() {
		defer close(done)
		queue.Run(ctx)
	}()
	return queue, func() {
		cancel()
		<-done
	}
}

// sendMail puts one delivery in the queue; ended gets its error.
func sendMail(t *testing.T, queue *MailQueue, ended chan<- error) {
	t.Helper()
	slot, err := queue.reserve()
	require.NoError(t, err)
	slot.send(mailJob{run: func(ctx context.Context) { ended <- queue.deliver(ctx, mail.Message{}) }})
}

// While a mail server says nothing, every send ends at its limit, so a full
// queue empties by itself: MailWorkers at a time, one limit after another.
func TestAMailServerThatNeverAnswersDoesNotHoldTheQueue(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		queue, stop := runQueue(t, sendFunc(neverAnswers))
		defer stop()
		ended := make(chan error, mailQueueCapacity)
		start := time.Now()
		for range mailQueueCapacity {
			sendMail(t, queue, ended)
		}
		_, err := queue.reserve()
		require.ErrorIs(t, err, errMailQueueFull)
		for i := range mailQueueCapacity {
			require.ErrorIs(t, <-ended, context.DeadlineExceeded)
			assert.Equal(t, time.Duration(i/MailWorkers+1)*mail.MaxSendTime, time.Since(start), "delivery %d", i+1)
		}
		synctest.Wait()
		assert.Zero(t, queue.Pending())
	})
}

// A queue full of invites that go nowhere takes nothing from the resets:
// they are accepted, and sent at once.
func TestStuckInvitesDoNotHoldResets(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		invites, stopInvites := runQueue(t, sendFunc(neverAnswers))
		defer stopInvites()
		resets, stopResets := runQueue(t, sendNothing{})
		defer stopResets()
		stuck := make(chan error, mailQueueCapacity)
		for range mailQueueCapacity {
			sendMail(t, invites, stuck)
		}
		start := time.Now()
		sent := make(chan error, 1)
		sendMail(t, resets, sent)
		require.NoError(t, <-sent)
		assert.Zero(t, time.Since(start), "without waiting for the invites")
		assert.Empty(t, stuck)
	})
}

// One recipient whose mail hangs leaves the other workers of the queue to
// the deliveries behind it.
func TestOneStuckDeliveryLetsTheNextOnesPass(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		first := make(chan struct{}, 1)
		first <- struct{}{}
		queue, stop := runQueue(t, sendFunc(func(ctx context.Context, message mail.Message) error {
			select {
			case <-first:
				return neverAnswers(ctx, message)
			default:
				return nil
			}
		}))
		defer stop()
		ended := make(chan error, mailQueueCapacity)
		start := time.Now()
		for range 6 {
			sendMail(t, queue, ended)
		}
		for range 5 {
			require.NoError(t, <-ended)
		}
		assert.Zero(t, time.Since(start))
		require.ErrorIs(t, <-ended, context.DeadlineExceeded)
	})
}
