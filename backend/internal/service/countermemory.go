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
// that are over go first, then the one touched longest ago, whoever it counts.
type counterMemory[K comparable, V any] struct {
	max int
	// over tells whether a counter counts nothing any more at now.
	over func(v V, now time.Time) bool
	// touched holds a *memoryCounter for each counter, the one touched longest
	// ago first; counters finds them by key.
	touched   *list.List
	counters  map[K]*list.Element
	clearedAt time.Time
}

type memoryCounter[K comparable, V any] struct {
	key   K
	value V
}

func newCounterMemory[K comparable, V any](size int, over func(v V, now time.Time) bool) *counterMemory[K, V] {
	return &counterMemory[K, V]{max: size, over: over, touched: list.New(), counters: map[K]*list.Element{}}
}

func (m *counterMemory[K, V]) at(e *list.Element) *memoryCounter[K, V] {
	c, _ := e.Value.(*memoryCounter[K, V])
	return c
}

// get returns the counter of key; the zero value, and false, when it has none.
func (m *counterMemory[K, V]) get(key K) (V, bool) {
	e, ok := m.counters[key]
	if !ok {
		var none V
		return none, false
	}
	return m.at(e).value, true
}

// put stores the counter of key, as the one touched last.
func (m *counterMemory[K, V]) put(key K, value V, now time.Time) {
	if e, ok := m.counters[key]; ok {
		m.at(e).value = value
		m.touched.MoveToBack(e)
		return
	}
	m.makeRoom(now)
	m.counters[key] = m.touched.PushBack(&memoryCounter[K, V]{key: key, value: value})
}

// set replaces the value of a counter that exists, without touching it.
func (m *counterMemory[K, V]) set(key K, value V) {
	if e, ok := m.counters[key]; ok {
		m.at(e).value = value
	}
}

func (m *counterMemory[K, V]) drop(key K) {
	if e, ok := m.counters[key]; ok {
		m.touched.Remove(e)
		delete(m.counters, key)
	}
}

// makeRoom leaves room for one more counter.
func (m *counterMemory[K, V]) makeRoom(now time.Time) {
	if len(m.counters) < m.max {
		return
	}
	if now.Sub(m.clearedAt) >= clearCountersEvery {
		m.clearedAt = now
		for key, e := range m.counters {
			if m.over(m.at(e).value, now) {
				m.drop(key)
			}
		}
	}
	if len(m.counters) >= m.max {
		m.drop(m.at(m.touched.Front()).key)
	}
}
