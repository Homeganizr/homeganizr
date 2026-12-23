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
	stop       chan struct{}
	once       sync.Once
}

func newDrip(size, part int, every time.Duration) *drip {
	return &drip{left: size, part: part, every: every, stop: make(chan struct{})}
}

func (d *drip) Read(p []byte) (int, error) {
	if d.left == 0 {
		return 0, io.EOF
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

// When every place is taken, even by one upload for each household, the slowest
// goes, but not one that only just began.
func TestTheSlowestUploadGivesItsPlace(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		g := NewUploadGate()
		g.process = instantly
		var uploads []*pictureUpload
		for n := range uploadsAtOnce {
			u, err := g.enter(fromAddress(t, fmt.Sprintf("192.0.2.%d", n/uploadsPerAddress)), uuid.New(), nil)
			require.NoError(t, err)
			g.arrived(u, 1000+n)
			uploads = append(uploads, u)
		}
		g.arrived(uploads[7], -900)
		ctx := fromAddress(t, "198.51.100.1")
		require.ErrorIs(t, add(ctx, g, uuid.New(), newDrip(10, 10, 0)), ErrPicturesBusy)
		time.Sleep(uploadGrace)
		require.NoError(t, add(ctx, g, uuid.New(), newDrip(10, 10, 0)))
		assert.Equal(t, uploadsAtOnce-1, g.InUse())
		assert.True(t, uploads[7].lostPlace())
	})
}

// Files that arrive and then stop hold much memory. The address that holds the
// most gives it back, not the household that needs a little.
func TestMemoryIsTakenFromWhoHoldsTheMost(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		g := NewUploadGate()
		g.process = instantly
		var refused atomic.Int32
		for n, address := range []string{"192.0.2.1", "192.0.2.2", "192.0.2.3"} {
			ctx := fromAddress(t, address)
			for range uploadsPerAddress - n {
				go func() {
					file := newDrip(picture.MaxBytes, uploadChunk, time.Millisecond)
					stalls := io.MultiReader(io.LimitReader(file, picture.MaxBytes-uploadChunk), newDrip(1, 1, time.Hour))
					if errors.Is(add(ctx, g, uuid.New(), stalls), ErrPicturesBusy) {
						refused.Add(1)
					}
				}()
			}
		}
		time.Sleep(time.Minute)
		ctx := fromAddress(t, "198.51.100.1")
		for range 5 {
			require.NoError(t, add(ctx, g, uuid.New(), newDrip(picture.MaxBytes, uploadChunk, time.Millisecond)))
		}
		assert.NotZero(t, refused.Load())
		g.mu.Lock()
		assert.LessOrEqual(t, g.held, uploadMemory)
		g.mu.Unlock()
		time.Sleep(2 * time.Hour)
		synctest.Wait()
		assert.Zero(t, g.InUse())
		assert.Zero(t, g.held)
	})
}

// A household whose files take long to decode waits for itself.
func TestCostlyFilesHoldUpTheirOwnHousehold(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		const long = 15 * time.Second
		g := NewUploadGate()
		g.process = func(_ context.Context, file []byte) (picture.Copies, error) {
			if len(file) == 1 {
				time.Sleep(long)
			}
			return picture.Copies{}, nil
		}
		costly := fromAddress(t, "192.0.2.1")
		for range 2 {
			household := uuid.New()
			for range uploadsPerHousehold {
				go func() { _ = add(costly, g, household, newDrip(1, 1, 0)) }()
			}
		}
		synctest.Wait()
		other, ctx := uuid.New(), fromAddress(t, "198.51.100.1")
		for range 4 { // each time, those of the others are waiting already
			start := time.Now()
			require.NoError(t, add(ctx, g, other, newDrip(2, 2, 0)))
			assert.LessOrEqual(t, time.Since(start), long, "it waits for the one being decoded, and no other")
			time.Sleep(time.Second)
		}
		time.Sleep(10 * time.Minute)
		synctest.Wait()
		assert.Zero(t, g.InUse())
		assert.False(t, g.decoding)
	})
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
