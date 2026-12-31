package service

import (
	"context"
	"math/rand/v2"
	"strconv"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/valkey/valkeytest"
)

// sharing is an account service that counts in limits and holds nothing else:
// what a server process is to the counts.
func sharing(limits store.LimitStore) *AccountService {
	return NewAccountService(AccountDeps{TwoStep: noTwoStep{}, Limits: limits, Now: time.Now}, AccountConfig{EmailLimit: 6, EmailWindow: 10 * time.Minute, NetworkLimit: 8})
}

// The scripts in Valkey and the counters in memory apply the same rules: the
// same tries and requests, in the same order, get the same answers from both.
func TestValkeyAndTheMemoryCountTriesAlike(t *testing.T) {
	t.Parallel()
	limits := valkeytest.New(t).Open(t.Context(), t)
	inMemory, inValkey := sharing(nil), sharing(limits)
	random := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // a repeatable sequence
	type pending struct{ memory, valkey countedTry }
	var open []pending
	now, paused := t0, 0
	for step := range 4000 {
		now = now.Add(time.Duration(random.IntN(40_000_000)) * time.Microsecond)
		if random.IntN(40) == 0 {
			now = now.Add(time.Duration(random.IntN(70)) * time.Minute)
		}
		client := Client{Address: strconv.Itoa(random.IntN(3)), Network: "n"}
		tries := inMemory.signInLimits(client, "member"+strconv.Itoa(random.IntN(2))+"@example.com")
		m, waitMemory := inMemory.countAnywhere(t.Context(), tries, now)
		v, waitValkey := inValkey.countAnywhere(t.Context(), tries, now)
		require.Equal(t, waitMemory, waitValkey, "step %d", step)
		if waitMemory > 0 {
			paused++
		} else {
			require.NotNil(t, v.shared, "counted in Valkey")
			require.Len(t, v.after, len(m.after))
			for i := range m.after {
				require.True(t, sameTries(m.after[i], v.after[i]), "step %d, %s: %+v, %+v", step, tries[i].key.by, m.after[i], v.after[i])
			}
			open = append(open, pending{m, v})
		}
		// Some tries turn out right, or are never checked, now or later.
		if len(open) > 0 && random.IntN(2) == 0 {
			i := random.IntN(len(open))
			p := open[i]
			open = append(open[:i], open[i+1:]...)
			switch random.IntN(3) {
			case 0:
				p.memory.right(t.Context())
				p.valkey.right(t.Context())
			case 1:
				p.memory.giveBack(t.Context(), triesPair, triesEmail)
				p.valkey.giveBack(t.Context(), triesPair, triesEmail)
			}
		}
	}
	assert.Greater(t, paused, 100, "the sequence meets pauses")
	assert.Less(t, paused, 3900, "and tries that count")
}

func TestValkeyAndTheMemoryCountRequestsAlike(t *testing.T) {
	t.Parallel()
	limits := valkeytest.New(t).Open(t.Context(), t)
	inMemory, inValkey := newRequestLimiter(nil, "g"), newRequestLimiter(limits, "g")
	random := rand.New(rand.NewPCG(3, 4)) //nolint:gosec // a repeatable sequence
	type pending struct{ memory, valkey func() }
	var open []pending
	now, refused := t0, 0
	for step := range 3000 {
		now = now.Add(time.Duration(random.IntN(60_000_000)) * time.Microsecond)
		asked := []requestLimit{
			{name: LimitInvites, per: perMailbox, value: strconv.Itoa(random.IntN(3)), max: 1, window: time.Minute},
			{name: LimitInvites, per: perHousehold, max: 20, window: time.Hour},
			{name: LimitInviteDaily, per: perHousehold, max: 200, window: 24 * time.Hour},
		}
		m, errMemory := inMemory.count(t.Context(), now, asked...)
		v, errValkey := inValkey.count(t.Context(), now, asked...)
		require.Equal(t, errMemory, errValkey, "step %d", step)
		if errMemory != nil {
			refused++
		} else {
			open = append(open, pending{m, v})
		}
		if len(open) > 0 && random.IntN(5) == 0 {
			i := random.IntN(len(open))
			open[i].memory()
			open[i].valkey()
			open = append(open[:i], open[i+1:]...)
		}
	}
	assert.Greater(t, refused, 100)
	assert.Less(t, refused, 2900)
	assert.Len(t, inMemory.memory.windows.counters, 5, "the sequence was counted in memory")
	assert.Empty(t, inValkey.memory.windows.counters, "and in Valkey only")
}

// A new server process goes on from the counts and the pauses of the one
// before.
func TestCountsAndPausesSurviveARestart(t *testing.T) {
	t.Parallel()
	space := valkeytest.New(t)
	process := func() *AccountService { return sharing(space.Open(t.Context(), t)) }
	client := Client{Address: "192.0.2.1"}
	try := func(s *AccountService, at time.Time) error {
		_, err := s.countTry(t.Context(), LimitSignIn, s.signInLimits(client, "ada@example.com"), at)
		return err
	}
	before := process()
	for range PairThreshold - 1 {
		require.NoError(t, try(before, t0))
	}
	after := process()
	require.NoError(t, try(after, t0.Add(time.Second)), "the fifth, which starts the pause")
	assert.Equal(t, 50*time.Second, retryAfter(t, try(process(), t0.Add(11*time.Second))))
	require.NoError(t, try(process(), t0.Add(61*time.Second)), "the pause is over")
	assert.Equal(t, 2*time.Minute, retryAfter(t, try(process(), t0.Add(61*time.Second))), "the next pause is longer")

	mail := func() error {
		_, err := newRequestLimiter(space.Open(t.Context(), t), "g").count(t.Context(), t0, perHour("mailbox", 1))
		return err
	}
	require.NoError(t, mail())
	assert.Equal(t, time.Hour, retryAfter(t, mail()))
}

// Tries and requests sent to two servers at once never exceed a limit.
func TestTwoServersTogetherNeverExceedALimit(t *testing.T) {
	t.Parallel()
	space := valkeytest.New(t)
	limits := []store.LimitStore{space.Open(t.Context(), t), space.Open(t.Context(), t)}
	servers := []*AccountService{sharing(limits[0]), sharing(limits[1])}
	mails := []*requestLimiter{newRequestLimiter(limits[0], "g"), newRequestLimiter(limits[1], "g")}
	var tries, requests atomic.Int32
	var wg sync.WaitGroup
	for i := range 100 {
		wg.Go(func() {
			s := servers[i%2]
			if _, err := s.countTry(t.Context(), LimitSignIn, s.signInLimits(Client{Address: "a"}, "ada@example.com"), t0); err == nil {
				tries.Add(1)
			}
			if _, err := mails[i%2].count(t.Context(), t0, perHour("a", 7)); err == nil {
				requests.Add(1)
			}
		})
	}
	wg.Wait()
	assert.Equal(t, int32(PairThreshold), tries.Load())
	assert.Equal(t, int32(7), requests.Load())
	for i := range servers {
		assert.Empty(t, servers[i].tries.counts.counters, "nothing was counted in memory")
	}
}

// While Valkey is away the server counts in memory, with the same limits: it
// neither lets tries through uncounted nor refuses everybody. Once Valkey is
// back it goes on from the counts there.
func TestWithoutValkeyTheServerCountsInMemory(t *testing.T) {
	t.Parallel()
	way := valkeytest.New(t).Way(t)
	s := sharing(way.Open(t.Context(), t))
	mails := newRequestLimiter(s.Limits, "g")
	try := func(address string) (countedTry, error) {
		return s.countTry(t.Context(), LimitSignIn, s.signInLimits(Client{Address: address}, address+"@example.com"), t0)
	}
	mail := func(value string) error {
		_, err := mails.count(t.Context(), t0, perHour(value, 1))
		return err
	}
	for range PairThreshold {
		_, err := try("a")
		require.NoError(t, err)
	}
	require.NoError(t, mail("a"))
	inFlight, err := try("c")
	require.NoError(t, err)

	way.Cut()
	inFlight.right(t.Context()) // it stays counted there: nothing fails
	for range PairThreshold {
		_, err := try("b")
		require.NoError(t, err)
	}
	_, err = try("b")
	assert.Equal(t, FirstPause, retryAfter(t, err), "the limit holds")
	require.NoError(t, mail("b"))
	require.Error(t, mail("b"))
	other, err := try("d")
	require.NoError(t, err, "others are not refused")
	other.right(t.Context())
	assert.Zero(t, s.tries.get(triesKey{triesAddress, "d"}), "a right try is given back in memory")

	way.Mend()
	require.Eventually(t, func() bool {
		_, _, err := s.Limits.CountTry(t.Context(), t0, tryLadder, []store.TryLimit{{By: "probe", Threshold: 1000}})
		return err == nil
	}, 10*time.Second, 5*time.Millisecond)
	_, err = try("a")
	assert.Equal(t, FirstPause, retryAfter(t, err), "the pause that Valkey kept")
	require.Error(t, mail("a"))
}

// A request that ended is still settled: its try is taken back.
func TestATryIsGivenBackAfterItsRequestEnded(t *testing.T) {
	t.Parallel()
	s := sharing(valkeytest.New(t).Open(t.Context(), t))
	ctx, cancel := context.WithCancel(t.Context())
	limits := []tryLimit{addressLimit("a")}
	try, err := s.countTry(ctx, LimitSignIn, limits, t0)
	require.NoError(t, err)
	cancel()
	try.giveBack(ctx, triesAddress)
	again, err := s.countTry(t.Context(), LimitSignIn, limits, t0)
	require.NoError(t, err)
	assert.Equal(t, 1, again.after[0].Failures)
}
