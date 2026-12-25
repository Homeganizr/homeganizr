package service

import (
	"context"
	"errors"
	"log/slog"
	"sync"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/mail"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

const (
	// mailQueueCapacity is how many deliveries one queue holds, the ones
	// being sent included, and MailWorkers how many it sends at once.
	mailQueueCapacity = 16
	MailWorkers       = 4

	// mailLookupTimeout bounds what a worker reads and writes before it sends.
	mailLookupTimeout = 30 * time.Second
	// mailDrainTimeout bounds everything a stopping queue does about the
	// jobs that are still waiting, all of them together.
	mailDrainTimeout = 5 * time.Second
)

// errMailQueueFull: the queue has no place left, or is stopping.
var errMailQueueFull = errors.New("the mail queue takes no more deliveries")

// MailSender delivers a rendered email.
type MailSender interface {
	Send(ctx context.Context, message mail.Message) error
}

// mailJob is one delivery in a queue.
type mailJob struct {
	// run sends it.
	run func(ctx context.Context)
	// drop, when set, records that it will never be sent: the queue stopped
	// while it was waiting. It must not send anything.
	drop func(ctx context.Context)
}

// MailQueue sends one kind of email after the request that asked for it was
// answered. Each kind has a queue of its own, so that a slow mail server and
// a burst of one kind never keep the other from being accepted.
type MailQueue struct {
	sender   MailSender
	stopping <-chan struct{}
	jobs     chan mailJob
	slots    chan struct{}
	// drainTimeout is mailDrainTimeout; tests shorten it.
	drainTimeout time.Duration
}

// NewMailQueue returns a queue that sends through sender and takes no more
// deliveries once ctx is cancelled. Run must run beside the servers.
func NewMailQueue(ctx context.Context, sender MailSender) *MailQueue {
	return &MailQueue{
		sender: sender, stopping: ctx.Done(),
		jobs:  make(chan mailJob, mailQueueCapacity),
		slots: make(chan struct{}, mailQueueCapacity),

		drainTimeout: mailDrainTimeout,
	}
}

// mailSlot is a reserved place in a queue. Exactly one of send and release
// uses it up; release after send does nothing.
type mailSlot struct {
	queue *MailQueue
	used  bool
}

// reserve takes a place in the queue before anything about the recipient is
// read or written, so every request sees the same overload answer while the
// queue is full: errMailQueueFull.
func (q *MailQueue) reserve() (*mailSlot, error) {
	select {
	case <-q.stopping:
		return nil, errMailQueueFull
	default:
	}
	select {
	case q.slots <- struct{}{}:
		return &mailSlot{queue: q}, nil
	default:
		return nil, errMailQueueFull
	}
}

// Pending is how many deliveries hold a place in the queue: reserved by a
// request, waiting, or being sent.
func (q *MailQueue) Pending() int { return len(q.slots) }

// send hands a job to the workers. The reservation guarantees it fits, so it
// never blocks; it is handed off even if the request has since been
// cancelled.
func (m *mailSlot) send(job mailJob) {
	m.used = true
	m.queue.jobs <- job
}

// release gives the place back when nothing was sent.
func (m *mailSlot) release() {
	if !m.used {
		m.used = true
		<-m.queue.slots
	}
}

// deliver sends message, within mail.MaxSendTime from now, so that a mail
// server that never answers holds a worker no longer than that.
func (q *MailQueue) deliver(ctx context.Context, message mail.Message) error {
	ctx, cancel := context.WithTimeout(ctx, mail.MaxSendTime)
	defer cancel()
	return q.sender.Send(ctx, message)
}

// Run delivers the queued jobs, MailWorkers at a time, until ctx is
// cancelled, then drops the ones still waiting (drain) and returns. A process
// that is killed runs none of this: its waiting jobs are lost with nothing
// recorded.
func (q *MailQueue) Run(ctx context.Context) {
	var workers sync.WaitGroup
	for range MailWorkers {
		workers.Go(func() { q.work(ctx) })
	}
	workers.Wait()
	q.drain(ctx)
}

func (q *MailQueue) work(ctx context.Context) {
	for ctx.Err() == nil {
		select {
		case <-ctx.Done():
		case job := <-q.jobs:
			// Both were ready: nothing is sent once the queue is stopping.
			if ctx.Err() != nil {
				q.drop(ctx, job)
				continue
			}
			// A panic ends this delivery alone, and its place in the queue is
			// still given back.
			observability.Guard(ctx, func() { job.run(ctx) })
			<-q.slots
		}
	}
}

// drain drops every job still waiting, and those of requests that had a
// place reserved when the queue stopped and hand them over now. It is done
// once it holds every place itself: then no job is queued and none can
// come. All of it takes at most drainTimeout; what is left after that is
// lost, as when the process is killed.
func (q *MailQueue) drain(ctx context.Context) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), q.drainTimeout)
	defer cancel()
	for held := 0; held < cap(q.slots); {
		select {
		case q.slots <- struct{}{}:
			held++
		case job := <-q.jobs:
			q.drop(ctx, job)
		case <-ctx.Done():
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "mail queue stopped before it was emptied")
			return
		}
	}
}

// drop records that job will not be sent and gives its place back.
func (q *MailQueue) drop(ctx context.Context, job mailJob) {
	if job.drop != nil {
		observability.Guard(ctx, func() { job.drop(ctx) })
	}
	<-q.slots
}
