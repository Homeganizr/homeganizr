package service

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"testing/synctest"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/picture"
)

// fromAddress is the context of a request from there.
func fromAddress(t *testing.T, address string) context.Context {
	t.Helper()
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPut, "/", nil)
	req.RemoteAddr = address + ":1000"
	seen := make(chan context.Context, 1)
	clientaddr.New(nil).Middleware(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) { seen <- r.Context() })).ServeHTTP(httptest.NewRecorder(), req)
	return <-seen
}

// drip is a file that arrives in parts, each some time after the one before.
type drip struct {
	left, part int
	every      time.Duration
	// trickle is how many bytes follow, one each 15 seconds.
	trickle int
	stop    chan struct{}
	once    sync.Once
}

func newDrip(size, part int, every time.Duration) *drip {
	return &drip{left: size, part: part, every: every, stop: make(chan struct{})}
}

func (d *drip) Read(p []byte) (int, error) {
	if d.left == 0 {
		if d.trickle == 0 {
			return 0, io.EOF
		}
		d.trickle--
		d.left, d.part, d.every = 1, 1, 15*time.Second
	}
	select {
	case <-time.After(d.every):
	case <-d.stop:
		return 0, errors.New("interrupted")
	}
	n := min(d.left, d.part, len(p))
	d.left -= n
	return n, nil
}

func (d *drip) Interrupt() { d.once.Do(func() { close(d.stop) }) }

// add goes through the gate as PictureService.set does.
func add(ctx context.Context, g *UploadGate, household uuid.UUID, file io.Reader) error {
	u, err := g.enter(ctx, household, file)
	if err != nil {
		return err
	}
	defer g.leave(u)
	chunks, err := g.receive(u)
	if err != nil {
		return err
	}
	_, err = g.decode(ctx, u, chunks)
	return err
}

func instantly(context.Context, []byte) (picture.Copies, error) { return picture.Copies{}, nil }

func TestAHouseholdHasThreeUploadsAtOnce(t *testing.T) {
	g, ctx, household := NewUploadGate(), fromAddress(t, "192.0.2.1"), uuid.New()
	var last *pictureUpload
	for range uploadsPerHousehold {
		u, err := g.enter(ctx, household, nil)
		require.NoError(t, err)
		last = u
	}
	_, err := g.enter(ctx, household, nil)
	require.ErrorIs(t, err, ErrPicturesBusy)
	g.leave(last)
	_, err = g.enter(ctx, household, nil)
	assert.NoError(t, err)
}

// The network with the most places gives one up, whatever their speed. When each
// has one, a file goes that could not arrive in time, once it had its grace.
func TestAPlaceIsTakenFromWhoHasTheMost(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		g := NewUploadGate()
		g.process = instantly
		var uploads []*pictureUpload
		for n := range uploadsAtOnce {
			u, err := g.enter(fromAddress(t, fmt.Sprintf("192.0.2.%d", max(n, 1))), uuid.New(), nil)
			require.NoError(t, err)
			g.arrived(u, 10_000_000)
			uploads = append(uploads, u)
		}
		ctx := fromAddress(t, "198.51.100.1")
		newcomer, err := g.enter(ctx, uuid.New(), nil)
		require.NoError(t, err)
		assert.True(t, uploads[0].lostPlace() != uploads[1].lostPlace(), "one of the two of one network")
		g.leave(newcomer)
		newcomer, err = g.enter(fromAddress(t, "198.51.100.2"), uuid.New(), nil)
		require.NoError(t, err)
		g.arrived(newcomer, 10_000_000)

		uploads[7].received = 1000
		require.ErrorIs(t, add(ctx, g, uuid.New(), newDrip(10, 10, 0)), ErrPicturesBusy, "it only just began")
		time.Sleep(uploadGrace)
		require.NoError(t, add(ctx, g, uuid.New(), newDrip(10, 10, 0)))
		assert.True(t, uploads[7].lostPlace())
	})
}

// A slow upload keeps the only place of its network while others have more,
// also when theirs cannot be taken.
func TestASlowUploadKeepsTheOnlyPlaceOfItsNetwork(t *testing.T) {
	for name, stored := range map[string]bool{"the others arrive": false, "the others are being stored": true} {
		t.Run(name, func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				g := NewUploadGate()
				honest, err := g.enter(fromAddress(t, "198.51.100.1"), uuid.New(), nil)
				require.NoError(t, err)
				g.arrived(honest, 40_000*20)
				for n := range uploadsAtOnce - 1 {
					u, err := g.enter(fromAddress(t, fmt.Sprintf("192.0.2.%d", n%13)), uuid.New(), nil)
					require.NoError(t, err)
					g.arrived(u, 60_000*20)
					u.fixed = stored
				}
				time.Sleep(20 * time.Second)
				for _, address := range []string{"192.0.2.12", "203.0.113.1"} { // one with seven places, and one with none
					_, _ = g.enter(fromAddress(t, address), uuid.New(), nil)
					assert.False(t, honest.lostPlace(), "for %s", address)
				}
			})
		})
	}
}

// Ending an upload that holds no memory would free none.
func TestMemoryIsTakenFromAnUploadThatHoldsSome(t *testing.T) {
	g := NewUploadGate()
	household, from := uuid.New(), fromAddress(t, "192.0.2.1")
	large, err := g.enter(from, household, nil)
	require.NoError(t, err)
	require.NoError(t, g.hold(large, uploadMemory))
	g.arrived(large, uploadMemory)
	began, err := g.enter(from, household, nil)
	require.NoError(t, err)
	other, err := g.enter(fromAddress(t, "198.51.100.1"), uuid.New(), nil)
	require.NoError(t, err)
	require.NoError(t, g.hold(other, uploadChunk))
	assert.True(t, large.lostPlace())
	assert.False(t, began.lostPlace())
}

// hoard sends a file that stops growing at that size and then trickles, and
// sends it again whenever it is refused, for as long as ctx lasts.
func hoard(ctx context.Context, g *UploadGate, household uuid.UUID, size int) {
	for ctx.Err() == nil {
		file := newDrip(size, uploadChunk, time.Millisecond)
		file.trickle = 12
		_ = add(ctx, g, household, file)
		time.Sleep(time.Second)
	}
}

// One person, with any number of households and one network, does nothing to a
// photo from elsewhere, whatever size of file they hold.
func TestOnePersonCannotKeepAPhotoOut(t *testing.T) {
	for name, address := range map[string]func(household, upload int) string{
		"one IPv4 address":        func(int, int) string { return "192.0.2.1" },
		"an IPv6 /64 a household": func(h, _ int) string { return fmt.Sprintf("[2001:db8:1:%x::1]", h) },
		"an IPv6 /64 an upload":   func(h, u int) string { return fmt.Sprintf("[2001:db8:1:%x::1]", 3*h+u) },
		"an IPv4 address and an IPv6 /48": func(h, u int) string {
			if u == 0 {
				return "192.0.2.1"
			}
			return fmt.Sprintf("[2001:db8:1:%x::1]", 3*h+u)
		},
	} {
		for _, size := range []int{2_100_000, 9_900_000} {
			t.Run(fmt.Sprintf("%s, %d bytes", name, size), func(t *testing.T) {
				synctest.Test(t, func(t *testing.T) {
					requirePhotosArrive(t, 24, size, picture.MaxBytes, address)
				})
			})
		}
	}
}

// The bound the comment of UploadGate gives: the largest file against eight
// networks that hold the most they can.
func TestTheLargestFilePassesAgainstEightNetworks(t *testing.T) {
	for _, size := range []int{4_000_000, 9_900_000} {
		synctest.Test(t, func(t *testing.T) {
			requirePhotosArrive(t, 24, size, picture.MaxBytes, func(h, _ int) string { return fmt.Sprintf("192.0.2.%d", h%8) })
		})
	}
}

// requirePhotosArrive sends photos at 1 MB a second from a household on its own
// network, while those households, three uploads each, hoard files of that size.
func requirePhotosArrive(t *testing.T, households, hoarded, photo int, address func(household, upload int) string) {
	t.Helper()
	g := NewUploadGate()
	g.process = instantly
	attack, stop := context.WithCancel(t.Context())
	for h := range households {
		household := uuid.New()
		for u := range uploadsPerHousehold {
			from := fromAddress(t, address(h, u))
			ctx, cancel := context.WithCancel(from)
			context.AfterFunc(attack, cancel)
			go hoard(ctx, g, household, hoarded)
		}
	}
	time.Sleep(30 * time.Second)
	ctx := fromAddress(t, "198.51.100.1")
	for range 6 {
		require.NoError(t, add(ctx, g, uuid.New(), newDrip(photo, uploadChunk, uploadChunk*time.Microsecond)))
		time.Sleep(time.Second)
	}
	stop()
	time.Sleep(time.Hour)
	synctest.Wait()
	assert.Zero(t, g.InUse())
	assert.Zero(t, g.held)
}

// A household whose files take long to decode waits for itself, also when it
// shares its address with the others.
func TestCostlyFilesHoldUpTheirOwnHousehold(t *testing.T) {
	for name, address := range map[string]string{"another address": "198.51.100.1", "the same address": "192.0.2.1"} {
		t.Run(name, func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				const long = 9 * time.Second
				g := NewUploadGate()
				g.process = func(_ context.Context, file []byte) (picture.Copies, error) {
					if len(file) == 1 {
						time.Sleep(long)
					}
					return picture.Copies{}, nil
				}
				for range 2 {
					household := uuid.New()
					for range uploadsPerHousehold {
						go func() { _ = add(fromAddress(t, "192.0.2.1"), g, household, newDrip(1, 1, 0)) }()
					}
				}
				synctest.Wait()
				other, ctx := uuid.New(), fromAddress(t, address)
				for n := range 4 { // each time, those of the others are waiting already
					start := time.Now()
					require.NoError(t, add(ctx, g, other, newDrip(2, 2, 0)))
					most := long // it waits for the one being decoded, and no other
					if n == 0 && name == "the same address" {
						most *= 2 // and for the first of the other household, which came before
					}
					assert.LessOrEqual(t, time.Since(start), most)
					time.Sleep(time.Second)
				}
				time.Sleep(10 * time.Minute)
				synctest.Wait()
				assert.Zero(t, g.InUse())
				assert.False(t, g.decoding)
			})
		})
	}
}

func TestAFileDoesNotWaitForTheDecoderForEver(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		g := NewUploadGate()
		stuck := make(chan struct{})
		g.process = func(context.Context, []byte) (picture.Copies, error) { <-stuck; return picture.Copies{}, nil }
		go func() { _ = add(t.Context(), g, uuid.New(), newDrip(1, 1, 0)) }()
		synctest.Wait()
		start := time.Now()
		require.ErrorIs(t, add(t.Context(), g, uuid.New(), newDrip(1, 1, 0)), ErrPicturesBusy)
		assert.Equal(t, decodeWait, time.Since(start))
		ctx, cancel := context.WithTimeout(t.Context(), time.Second)
		defer cancel()
		require.ErrorIs(t, add(ctx, g, uuid.New(), newDrip(1, 1, 0)), context.DeadlineExceeded)
		close(stuck)
		synctest.Wait()
		g.process = instantly
		require.NoError(t, add(t.Context(), g, uuid.New(), newDrip(1, 1, 0)))
		assert.Zero(t, g.InUse())
	})
}

// Whatever happens at once, no ceiling is passed and everything is given back.
func TestTheCeilingsHoldForManyAtOnce(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		g := NewUploadGate()
		var decoding, stored atomic.Int32
		g.process = func(context.Context, []byte) (picture.Copies, error) {
			assert.EqualValues(t, 1, decoding.Add(1), "one at a time")
			time.Sleep(10 * time.Millisecond)
			decoding.Add(-1)
			stored.Add(1)
			return picture.Copies{}, nil
		}
		var all sync.WaitGroup
		households := []uuid.UUID{}
		for range 100 {
			households = append(households, uuid.New())
		}
		for n := range 400 {
			ctx := fromAddress(t, fmt.Sprintf("192.0.2.%d", n%63))
			all.Go(func() {
				time.Sleep(time.Duration(n%50) * 20 * time.Millisecond)
				err := add(ctx, g, households[n%len(households)], newDrip(picture.MaxBytes-n, 32<<10, time.Duration(n%5+1)*time.Millisecond))
				if err != nil {
					assert.ErrorIs(t, err, ErrPicturesBusy)
				}
			})
		}
		done := make(chan struct{})
		go func() { all.Wait(); close(done) }()
		most := 0
		for running := true; running; {
			select {
			case <-done:
				running = false
			case <-time.After(time.Millisecond):
				g.mu.Lock()
				held, by := 0, map[uuid.UUID]int{}
				for u := range g.uploads {
					held += u.held
					by[u.household]++
					assert.LessOrEqual(t, by[u.household], uploadsPerHousehold)
				}
				assert.Equal(t, g.held, held)
				assert.LessOrEqual(t, held, uploadMemory)
				assert.LessOrEqual(t, len(g.uploads), uploadsAtOnce)
				most = max(most, held)
				g.mu.Unlock()
			}
		}
		assert.Greater(t, most, uploadMemory*9/10, "the test reaches the ceiling")
		assert.NotZero(t, stored.Load())
		assert.Zero(t, g.InUse())
		assert.Zero(t, g.held)
		assert.Empty(t, g.waiting)
	})
}
