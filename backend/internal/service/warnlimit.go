package service

import (
	"sync"
	"time"
)

// warnLimiter keeps a Warn that a flood could repeat thousands of times to
// one line per interval for each kind, counting what it held back.
type warnLimiter struct {
	every time.Duration
	mu    sync.Mutex
	kinds map[string]*warnKind
}

type warnKind struct {
	loggedAt time.Time
	held     int
}

func newWarnLimiter(every time.Duration) *warnLimiter {
	return &warnLimiter{every: every, kinds: map[string]*warnKind{}}
}

// note records one occurrence of kind at now. It returns how many
// occurrences the line to write now stands for (this one and those held back
// since the last line), or 0 when no line is due.
func (w *warnLimiter) note(kind string, now time.Time) int {
	w.mu.Lock()
	defer w.mu.Unlock()
	k, ok := w.kinds[kind]
	if !ok {
		k = &warnKind{}
		w.kinds[kind] = k
	}
	k.held++
	if ok && now.Sub(k.loggedAt) < w.every {
		return 0
	}
	n := k.held
	k.loggedAt, k.held = now, 0
	return n
}
