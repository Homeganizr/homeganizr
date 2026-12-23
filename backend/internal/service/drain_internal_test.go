package service

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// stoppedWorker runs a worker that is already stopping, and closes done when
// it has returned.
func stoppedWorker(t *testing.T, queue *Confirmations) (done chan struct{}) {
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
		t.Fatal("the worker did not return")
	}
}

// A request that reserved its place before the worker stopped hands its job
// over afterwards: the worker waits for it and drops it, unsent.
func TestAStoppingWorkerDropsAJobHandedOverLate(t *testing.T) {
	queue := NewConfirmations(t.Context(), nil, sendNothing{}, "")
	slot, err := queue.reserveMail()
	require.NoError(t, err)
	done := stoppedWorker(t, queue)
	select {
	case <-done:
		t.Fatal("the worker left a reserved place behind")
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
func TestAStoppingWorkerIsBounded(t *testing.T) {
	queue := NewConfirmations(t.Context(), nil, sendNothing{}, "")
	queue.drainTimeout = 200 * time.Millisecond
	for range mailQueueCapacity - 1 {
		slot, err := queue.reserveMail()
		require.NoError(t, err)
		slot.send(mailJob{
			run:  func(context.Context) {},
			drop: func(ctx context.Context) { <-ctx.Done() },
		})
	}
	// And one place that is never used nor given back.
	_, err := queue.reserveMail()
	require.NoError(t, err)
	start := time.Now()
	returned(t, stoppedWorker(t, queue))
	assert.Less(t, time.Since(start), 2*time.Second)
}
