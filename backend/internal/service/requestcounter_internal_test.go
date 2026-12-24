package service

import (
	"strconv"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func perHour(value string, most int) requestLimit {
	return requestLimit{name: LimitInvites, per: perAddress, value: value, max: most, window: time.Hour}
}

// retryAfter is the wait of a refusal, which err must be.
func retryAfter(t *testing.T, err error) time.Duration {
	t.Helper()
	var refused *TooManyError
	require.ErrorAs(t, err, &refused)
	return refused.RetryAfter
}

func TestALimitRefusesUntilItsWindowEnds(t *testing.T) {
	c := newRequestCounter(10)
	for i := range 2 {
		_, err := c.count(t0.Add(time.Duration(i)*time.Minute), perHour("a", 2))
		require.NoError(t, err)
	}
	_, err := c.count(t0.Add(10*time.Minute), perHour("a", 2))
	assert.Equal(t, 50*time.Minute, retryAfter(t, err), "the hour starts at the first request")
	_, err = c.count(t0.Add(10*time.Minute), perHour("b", 2))
	require.NoError(t, err, "another value has its own count")
	_, err = c.count(t0.Add(time.Hour-time.Millisecond), perHour("a", 2))
	assert.Equal(t, time.Second, retryAfter(t, err), "a second at least")
	_, err = c.count(t0.Add(time.Hour), perHour("a", 2))
	require.NoError(t, err)
}

func TestARefusedRequestCountsNowhere(t *testing.T) {
	c := newRequestCounter(10)
	_, err := c.count(t0, perHour("address", 1))
	require.NoError(t, err)
	for range 5 {
		_, err = c.count(t0, perHour("network", 2), perHour("address", 1))
		require.Error(t, err)
	}
	_, err = c.count(t0, perHour("network", 2), perHour("other", 1))
	require.NoError(t, err)
	_, err = c.count(t0, perHour("network", 2), perHour("third", 1))
	require.NoError(t, err)
}

func TestARequestGivenBackDoesNotCount(t *testing.T) {
	c := newRequestCounter(10)
	giveBack, err := c.count(t0, perHour("a", 1), perHour("b", 1))
	require.NoError(t, err)
	giveBack()
	assert.Empty(t, c.windows.counters)

	// Given back once its window is over and another has started, it takes
	// nothing from the new one.
	giveBack, err = c.count(t0, perHour("a", 1))
	require.NoError(t, err)
	_, err = c.count(t0.Add(time.Hour), perHour("a", 1))
	require.NoError(t, err)
	giveBack()
	_, err = c.count(t0.Add(time.Hour), perHour("a", 1))
	require.Error(t, err)
}

func TestRequestsSentTogetherNeverExceedTheLimit(t *testing.T) {
	c := newRequestCounter(50)
	var allowed atomic.Int32
	var wg sync.WaitGroup
	for i := range 50 {
		wg.Go(func() {
			for range 20 {
				if _, err := c.count(t0, perHour("a", 7)); err == nil {
					allowed.Add(1)
				}
			}
			giveBack, err := c.count(t0, perHour("own "+strconv.Itoa(i%10), 100))
			if assert.NoError(t, err) {
				giveBack()
			}
		})
	}
	wg.Wait()
	assert.Equal(t, int32(7), allowed.Load())
	assert.Len(t, c.windows.counters, 1, "what was given back is gone")
}
