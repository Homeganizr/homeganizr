package valkey_test

import (
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/valkey"
	"github.com/homeganizr/homeganizr/backend/internal/store/valkey/valkeytest"
)

var (
	t0     = time.Date(2026, 12, 5, 9, 0, 0, 0, time.UTC)
	ladder = store.TryLadder{First: time.Minute, Max: 15 * time.Minute, ForgetAfter: time.Hour, MaxLevel: 8}
)

func address(value string) store.TryLimit {
	return store.TryLimit{By: "address", Value: value, Threshold: 3}
}

func email(value string) store.TryLimit {
	return store.TryLimit{By: "email", Value: value, Threshold: 50, Window: time.Hour, Places: 1 << 16}
}

func perHour(value string, most int) store.RequestLimit {
	return store.RequestLimit{Name: "invites", By: "mailbox", Value: value, Max: most, Window: time.Hour}
}

// No key says whose count it is, and every key ends by itself.
func TestKeysHoldNoPersonalDataAndExpire(t *testing.T) {
	t.Parallel()
	space := valkeytest.New(t)
	l := space.Open(t.Context(), t)
	limits := []store.TryLimit{address("192.0.2.77"), {By: "email_and_address", Value: "ada@example.com\x00192.0.2.77", Threshold: 5}, email("ada@example.com")}
	first, _, err := l.CountTry(t.Context(), t0, ladder, limits)
	require.NoError(t, err)
	_, _, err = l.CountTry(t.Context(), t0.Add(time.Second), ladder, limits)
	require.NoError(t, err)
	_, _, _, err = l.CountRequest(t.Context(), t0, "mail", []store.RequestLimit{perHour("ada@example.com", 5), perHour("bob@example.com", 5)})
	require.NoError(t, err)
	require.NoError(t, l.SettleTry(t.Context(), []store.SettledTry{{Limit: limits[0], CountedTry: first[0]}}), "given back after another was counted")

	keys := space.Keys(t)
	assert.Len(t, keys, 3+1+2+1+1, "the counts, an index for each group, and the key of the hashes")
	for _, key := range keys {
		if strings.HasSuffix(key, ":secret") {
			continue // it outlasts the counts
		}
		ttl, err := space.Client.Do(t.Context(), space.Client.B().Pttl().Key(key).Build()).AsInt64()
		require.NoError(t, err)
		assert.Positive(t, ttl, key)
		assert.LessOrEqual(t, ttl, time.Hour.Milliseconds(), key)
		value := ""
		if !strings.Contains(key, ":index:") {
			value, err = space.Client.Do(t.Context(), space.Client.B().Get().Key(key).Build()).ToString()
			require.NoError(t, err)
		}
		for _, personal := range []string{"@", "example", "192.0.2"} {
			assert.NotContains(t, key+" "+value, personal)
		}
	}
}

// A flood of addresses takes no more room than there is: the counts touched
// longest ago go. An email's count is never one of them.
func TestAFloodTakesNoMoreRoomThanThereIs(t *testing.T) {
	t.Parallel()
	space := valkeytest.New(t)
	l := space.Open(t.Context(), t, func(o *valkey.Options) { o.Room = 10 })
	_, _, err := l.CountTry(t.Context(), t0, ladder, []store.TryLimit{address("first"), email("ada@example.com")})
	require.NoError(t, err)
	for i := range 40 {
		at := t0.Add(time.Duration(i+1) * time.Second)
		_, _, err := l.CountTry(t.Context(), at, ladder, []store.TryLimit{address(strconv.Itoa(i))})
		require.NoError(t, err)
		_, _, _, err = l.CountRequest(t.Context(), at, "mail", []store.RequestLimit{perHour(strconv.Itoa(i), 5)})
		require.NoError(t, err)
	}
	assert.Len(t, space.Keys(t), 10+1+1+10+1+1, "ten addresses, the email, ten windows, two indexes, the key of the hashes")
	counted, _, err := l.CountTry(t.Context(), t0.Add(time.Minute), ladder, []store.TryLimit{address("first"), address("39"), email("ada@example.com")})
	require.NoError(t, err)
	assert.Equal(t, 1, counted[0].After.Failures, "forgotten")
	assert.Equal(t, 2, counted[1].After.Failures)
	assert.Equal(t, 2, counted[2].After.Failures, "the email's count stays")
}

// Where an email is counted depends on a secret that is Valkey's own: every
// server that uses it agrees, and nobody can tell from outside which emails
// share a place.
func TestAnEmailsPlaceCannotBeWorkedOut(t *testing.T) {
	t.Parallel()
	place := func(space valkeytest.Space) string {
		_, _, err := space.Open(t.Context(), t).CountTry(t.Context(), t0, ladder, []store.TryLimit{email("ada@example.com")})
		require.NoError(t, err)
		var places []string
		for _, key := range space.Keys(t) {
			if _, at, ok := strings.Cut(key, "tries:email:"); ok {
				places = append(places, at)
			}
		}
		require.Len(t, places, 1, "every server counts at the same place")
		return places[0]
	}
	seen := map[string]bool{}
	for range 3 {
		space := valkeytest.New(t)
		seen[place(space)] = true
		seen[place(space)] = true
	}
	assert.Greater(t, len(seen), 1, "another Valkey, another place")
}

// While Valkey is away the calls fail at once, and the log says so once, and
// once that it is back.
func TestAValkeyThatGoesAndComesBack(t *testing.T) {
	t.Parallel()
	way := valkeytest.New(t).Way(t)
	logger, logs := logtest.New(t)
	ctx := observability.WithLogger(t.Context(), logger)
	l := way.Open(ctx, t)
	count := func() error {
		_, _, err := l.CountTry(ctx, t0, store.TryLadder{First: time.Minute, Max: time.Minute, ForgetAfter: time.Hour, MaxLevel: 8},
			[]store.TryLimit{{By: "address", Value: "a", Threshold: 1000}})
		return err
	}
	require.NoError(t, count())

	way.Cut()
	require.Error(t, count())
	for range 20 {
		require.Error(t, count())
		time.Sleep(5 * time.Millisecond) // long enough for several to try Valkey again
	}
	assert.Equal(t, "WARN", logs.One("Valkey does not answer: the sign-in and mail limits are counted in memory until it is back").Level)
	assert.Empty(t, logs.Find("Valkey is back: the sign-in and mail limits are counted there again"))

	way.Mend()
	require.Eventually(t, func() bool { return count() == nil }, 10*time.Second, 5*time.Millisecond)
	assert.Equal(t, "INFO", logs.One("Valkey is back: the sign-in and mail limits are counted there again").Level)
	logs.One("Valkey does not answer: the sign-in and mail limits are counted in memory until it is back")
}

// A Valkey that hangs holds up one request for a moment, and the next ones not
// at all.
func TestAValkeyThatHangsDoesNotSlowTheServer(t *testing.T) {
	t.Parallel()
	way := valkeytest.New(t).Way(t)
	l := way.Open(t.Context(), t, func(o *valkey.Options) { o.Timeout, o.RetryEvery = 200*time.Millisecond, time.Hour })
	way.Silence()
	started := time.Now()
	for range 1000 {
		_, _, err := l.CountTry(t.Context(), t0, ladder, []store.TryLimit{address("a")})
		require.Error(t, err)
	}
	assert.Less(t, time.Since(started), 3*time.Second)
	_, _, err := l.CountTry(t.Context(), t0, ladder, []store.TryLimit{address("a")})
	assert.ErrorIs(t, err, valkey.ErrAway)
}

// The server starts while Valkey is down, and uses it once it is there.
func TestAValkeyThatIsDownAtTheStart(t *testing.T) {
	t.Parallel()
	way := valkeytest.New(t).Way(t)
	way.Cut()
	l := way.Open(t.Context(), t)
	_, _, err := l.CountTry(t.Context(), t0, ladder, []store.TryLimit{address("a")})
	require.Error(t, err)
	way.Mend()
	require.Eventually(t, func() bool {
		_, _, err := l.CountTry(t.Context(), t0, ladder, []store.TryLimit{address("a")})
		return err == nil
	}, 10*time.Second, 5*time.Millisecond)
}

func TestAURLThatCannotBeRead(t *testing.T) {
	t.Parallel()
	_, err := valkey.Open(t.Context(), "http://cache:6379", valkey.Options{})
	require.Error(t, err)
}
