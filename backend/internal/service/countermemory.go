package service

import (
	"container/list"
	"time"
)

// maxCounters is how many counters each counterMemory holds: far more than
// a household ever has, and little memory when a flood fills it.
const maxCounters = 100_000

// clearCountersEvery is how often, at most, a full counterMemory is read
// whole for the counters that are over.
const clearCountersEvery = time.Minute

// counterMemory keeps counters in the memory of this process, the only one
// the server runs: the wrong tries (tryCounter) and the requests (requestCounter),
// which lock around it. A restart forgets them, and that is accepted: they
// count for an hour or so, a day at most. What must outlast a restart is
// counted in the database: a device's wrong tries (devices.go) and the agent
// tokens a member creates (agents.go).
//
// It holds max counters. Full, it makes room for a new one: the counters
// that are over go first, then the one touched longest ago. A counter that is
// kept is only dropped once it is over.
type counterMemory[K comparable, V any] struct {
	max int
	// over tells whether a counter counts nothing any more at now.
	over     func(v V, now time.Time) bool
	counters map[K]*memoryCounter[V]
	// touched holds the keys that are not kept, the one touched longest ago
	// first.
	touched   *list.List
	clearedAt time.Time
}

type memoryCounter[V any] struct {
	value V
	// place is the key's place in touched, nil for a counter that is kept.
	place *list.Element
}

func newCounterMemory[K comparable, V any](size int, over func(v V, now time.Time) bool) *counterMemory[K, V] {
	return &counterMemory[K, V]{max: size, over: over, counters: map[K]*memoryCounter[V]{}, touched: list.New()}
}

// get returns the counter of key; the zero value, and false, when it has none.
func (m *counterMemory[K, V]) get(key K) (V, bool) {
	c, ok := m.counters[key]
	if !ok {
		var none V
		return none, false
	}
	return c.value, true
}

// put stores the counter of key, as the one touched last.
func (m *counterMemory[K, V]) put(key K, value V, keep bool, now time.Time) {
	c, ok := m.counters[key]
	if !ok {
		m.makeRoom(now)
		c = &memoryCounter[V]{}
		m.counters[key] = c
	}
	c.value = value
	if c.place != nil {
		m.touched.Remove(c.place)
		c.place = nil
	}
	if !keep {
		c.place = m.touched.PushBack(key)
	}
}

// set replaces the value of a counter that exists, without touching it.
func (m *counterMemory[K, V]) set(key K, value V) {
	if c, ok := m.counters[key]; ok {
		c.value = value
	}
}

func (m *counterMemory[K, V]) drop(key K) {
	c, ok := m.counters[key]
	if !ok {
		return
	}
	if c.place != nil {
		m.touched.Remove(c.place)
	}
	delete(m.counters, key)
}

// makeRoom leaves room for one more counter.
func (m *counterMemory[K, V]) makeRoom(now time.Time) {
	if len(m.counters) < m.max {
		return
	}
	if now.Sub(m.clearedAt) >= clearCountersEvery {
		m.clearedAt = now
		for key, c := range m.counters {
			if m.over(c.value, now) {
				m.drop(key)
			}
		}
	}
	for len(m.counters) >= m.max && m.touched.Len() > 0 {
		key, _ := m.touched.Front().Value.(K)
		m.drop(key)
	}
}
