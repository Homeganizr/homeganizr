package service

import (
	"sync"
	"time"

	"github.com/google/uuid"
)

// MemberLimiter is a token bucket per member, in this process's memory: a
// member may make Burst requests at once, then RatePerMinute a minute. It
// limits the schedule preview, which the task editor calls as the person
// types. With several instances each keeps its own buckets, which is enough
// for this limit: it protects the server from a runaway client, it does not
// guard a secret (sign-in tries are counted in PostgreSQL).
type MemberLimiter struct {
	mu        sync.Mutex
	perSecond float64
	burst     float64
	now       func() time.Time
	buckets   map[uuid.UUID]*bucket
	swept     time.Time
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
		buckets:   map[uuid.UUID]*bucket{},
	}
}

// Allow takes one request from member's bucket. When it is empty it returns
// false and how long until a request is allowed again.
func (l *MemberLimiter) Allow(member uuid.UUID) (bool, time.Duration) {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := l.now()
	l.sweep(now)
	b, ok := l.buckets[member]
	if !ok {
		b = &bucket{tokens: l.burst, at: now}
		l.buckets[member] = b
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
