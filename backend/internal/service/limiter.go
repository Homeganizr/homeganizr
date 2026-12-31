package service

import (
	"context"
	"sync"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
)

// MemberLimiter is a token bucket per member, in this process's memory: a
// member may make Burst requests at once, then RatePerMinute a minute. It
// limits the schedule preview, which the task editor calls as the person
// types. It protects the server from a runaway client; it does not guard a
// secret (tries.go does). When many strangers share a member (PerClient), each
// network they come from has a bucket of its own.
type MemberLimiter struct {
	mu        sync.Mutex
	perSecond float64
	burst     float64
	now       func() time.Time
	perClient bool
	buckets   map[bucketKey]*bucket
	swept     time.Time
}

// bucketKey is whose bucket it is; client is "" unless perClient.
type bucketKey struct {
	member uuid.UUID
	client string
}

type bucket struct {
	tokens float64
	at     time.Time
}

// limiterIdle is how long an untouched bucket is kept: by then it is full,
// and a fresh one is the same.
const limiterIdle = 10 * time.Minute

// NewMemberLimiter returns a limiter of ratePerMinute requests a minute per
// member, with bursts of burst.
func NewMemberLimiter(ratePerMinute, burst int, now func() time.Time) *MemberLimiter {
	return &MemberLimiter{
		perSecond: float64(ratePerMinute) / 60,
		burst:     float64(max(burst, 1)),
		now:       now,
		buckets:   map[bucketKey]*bucket{},
	}
}

// PerClient makes the limiter keep a bucket per member and client network (an
// IPv4 address, an IPv6 /48), for a public demo, where one visitor must not use
// up what the others may do. Call it before the first Allow. It returns l.
func (l *MemberLimiter) PerClient() *MemberLimiter {
	l.perClient = true
	return l
}

// Allow takes one request from member's bucket. When it is empty it returns
// false and how long until a request is allowed again.
func (l *MemberLimiter) Allow(ctx context.Context, member uuid.UUID) (bool, time.Duration) {
	key := bucketKey{member: member}
	if l.perClient {
		key.client = clientaddr.WidestKey(clientaddr.From(ctx))
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	now := l.now()
	l.sweep(now)
	b, ok := l.buckets[key]
	if !ok {
		b = &bucket{tokens: l.burst, at: now}
		l.buckets[key] = b
	}
	if elapsed := now.Sub(b.at); elapsed > 0 {
		b.tokens = min(l.burst, b.tokens+elapsed.Seconds()*l.perSecond)
	}
	b.at = now
	if b.tokens >= 1 {
		b.tokens--
		return true, 0
	}
	if l.perSecond <= 0 {
		return false, time.Minute
	}
	wait := time.Duration((1 - b.tokens) / l.perSecond * float64(time.Second))
	return false, max(wait, time.Second)
}

// sweep drops idle buckets, at most once per limiterIdle.
func (l *MemberLimiter) sweep(now time.Time) {
	if now.Sub(l.swept) < limiterIdle {
		return
	}
	l.swept = now
	for id, b := range l.buckets {
		if now.Sub(b.at) >= limiterIdle {
			delete(l.buckets, id)
		}
	}
}
