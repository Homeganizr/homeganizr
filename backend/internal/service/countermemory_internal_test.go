package service

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
)

// memoryOf returns a counterMemory of three counters whose values are the
// times they are over.
func memoryOf(keys ...string) *counterMemory[string, time.Time] {
	m := newCounterMemory[string](3, func(end, now time.Time) bool { return !now.Before(end) })
	for i, key := range keys {
		m.put(key, t0.Add(time.Duration(10-i)*time.Hour), t0)
	}
	return m
}

func (m *counterMemory[K, V]) keys() []K {
	keys := make([]K, 0, len(m.counters))
	for key := range m.counters {
		keys = append(keys, key)
	}
	return keys
}

func TestAFullCounterMemoryDropsTheCounterTouchedLongestAgo(t *testing.T) {
	m := memoryOf("a", "b", "c")
	m.put("a", t0.Add(time.Hour), t0)
	m.put("d", t0.Add(time.Hour), t0)
	assert.ElementsMatch(t, []string{"a", "c", "d"}, m.keys(), "a was touched again, so b goes")
	assert.Equal(t, 3, m.touched.Len())
}

func TestAFullCounterMemoryDropsWhatIsOverFirst(t *testing.T) {
	m := memoryOf("a", "b", "c")
	m.put("c", t0.Add(time.Minute), t0)
	m.put("d", t0.Add(time.Hour), t0.Add(time.Minute))
	assert.ElementsMatch(t, []string{"a", "b", "d"}, m.keys(), "c is over, though it was touched last")
}

// The whole memory is read at most once per clearCountersEvery, however many
// counters are made while it is full.
func TestAFullCounterMemoryIsNotReadWholeForEachNewCounter(t *testing.T) {
	reads := 0
	m := newCounterMemory[int](100, func(struct{}, time.Time) bool { reads++; return false })
	for i := range 1000 {
		m.put(i, struct{}{}, t0)
	}
	assert.Equal(t, 100, reads)
	m.put(1000, struct{}{}, t0.Add(clearCountersEvery))
	assert.Equal(t, 200, reads)
	assert.Len(t, m.counters, 100)
}
