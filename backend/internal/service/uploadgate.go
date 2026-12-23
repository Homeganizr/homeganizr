package service

import (
	"context"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"slices"
	"sync"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/picture"
)

const (
	// uploadsAtOnce is how many pictures the process receives at once. A file
	// costs memory only for what arrived of it, so there are many places: a slow
	// one is not in the way of the others. uploadsPerHousehold and
	// uploadsPerAddress are how many may be one household's, and may come from
	// one address.
	uploadsAtOnce       = 100
	uploadsPerHousehold = 3
	uploadsPerAddress   = 8
	// uploadMemory is the most bytes of files held at once, the one being
	// decoded aside.
	uploadMemory = 100_000_000
	// uploadChunk is how much memory an upload takes at a time.
	uploadChunk = 64 << 10
	// uploadGrace is how long an upload keeps its place whatever its speed.
	uploadGrace = 10 * time.Second
	// decodeWait is how long a file waits to be decoded: one is at a time,
	// because it is what takes memory (picture.MaxDecodeMemory).
	decodeWait = 60 * time.Second
	// decodeMemory is how fast the time spent on the files of a household is
	// forgotten: half of it in this time.
	decodeMemory = time.Minute
)

// UploadGate shares out what pictures cost while they are added: places,
// memory and the one decoder. When something runs out, whoever takes the most
// of it gives some back, and not whoever comes last. So neither one household,
// nor one address, nor several households with slow files keep the others out.
//
// An upload that loses its place ends with ErrPicturesBusy, as one that finds
// none does.
type UploadGate struct {
	mu      sync.Mutex
	uploads map[*pictureUpload]struct{}
	held    int // bytes, of all uploads
	// decoding says that a file is being decoded, waiting are those whose turn
	// comes later, in the order they came.
	decoding bool
	waiting  []*pictureUpload
	// spent is the time the decoder worked lately, by household and by address.
	spent map[any]spentTime
	// process is picture.Process.
	process func(ctx context.Context, file []byte) (picture.Copies, error)
}

type spentTime struct {
	time time.Duration
	at   time.Time
}

func (s spentTime) left(now time.Time) time.Duration {
	return time.Duration(float64(s.time) * math.Exp2(-float64(now.Sub(s.at))/float64(decodeMemory)))
}

// pictureUpload is one picture between its request and its answer. The gate's
// lock guards what changes.
type pictureUpload struct {
	household uuid.UUID
	address   string // empty when unknown
	from      io.Reader
	start     time.Time
	received  int // bytes that arrived
	held      int // bytes of memory
	whole     bool
	// fixed: it is with the decoder or beyond, and cannot lose its place.
	fixed bool
	turn  chan struct{} // closed when the decoder is its
	gone  chan struct{} // closed when it lost its place
}

func NewUploadGate() *UploadGate {
	return &UploadGate{uploads: map[*pictureUpload]struct{}{}, spent: map[any]spentTime{}, process: picture.Process}
}

// enter takes a place for the file in from, or returns ErrPicturesBusy at once.
// The caller calls leave when the picture is stored or refused.
func (g *UploadGate) enter(ctx context.Context, household uuid.UUID, from io.Reader) (*pictureUpload, error) {
	u := &pictureUpload{household: household, from: from, start: time.Now(), turn: make(chan struct{}), gone: make(chan struct{})}
	if address := clientaddr.From(ctx); address.IsValid() {
		u.address = clientaddr.Key(address)
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.count(func(o *pictureUpload) bool { return o.household == household }) >= uploadsPerHousehold {
		return nil, ErrPicturesBusy
	}
	neighbour := func(o *pictureUpload) bool { return o.address == u.address }
	if u.address != "" && g.count(neighbour) >= uploadsPerAddress && !g.freePlace(household, neighbour) {
		return nil, ErrPicturesBusy
	}
	anyone := func(*pictureUpload) bool { return true }
	if g.count(anyone) >= uploadsAtOnce && !g.freePlace(household, anyone) {
		return nil, ErrPicturesBusy
	}
	g.uploads[u] = struct{}{}
	return u, nil
}

func (g *UploadGate) count(which func(*pictureUpload) bool) (n int) {
	for u := range g.uploads {
		if which(u) {
			n++
		}
	}
	return n
}

// freePlace takes the place of one of those uploads for the household. It
// chooses one of a household that has two more than this one; when there is
// none, the slowest file, once it had its time.
func (g *UploadGate) freePlace(household uuid.UUID, among func(*pictureUpload) bool) bool {
	places := map[uuid.UUID]int{}
	for u := range g.uploads {
		places[u.household]++
	}
	now := time.Now()
	var victim *pictureUpload
	most, slowest := 0, 0.0
	for u := range g.uploads {
		if u.fixed || u.household == household || !among(u) {
			continue
		}
		has := places[u.household]
		if has < places[household]+2 {
			if u.whole || now.Sub(u.start) < uploadGrace {
				continue
			}
			has = 0
		}
		if speed := u.speed(now); victim == nil || has > most || has == most && speed < slowest {
			victim, most, slowest = u, has, speed
		}
	}
	if victim == nil {
		return false
	}
	g.remove(victim)
	return true
}

// speed is in bytes a second since the start; that of a whole file is beyond
// any other.
func (u *pictureUpload) speed(now time.Time) float64 {
	if u.whole {
		return math.Inf(1)
	}
	return float64(u.received) / max(now.Sub(u.start), time.Millisecond).Seconds()
}

// hold gives the upload more memory. When there is none, the address that holds
// the most gives up a file, from its household that holds the most.
func (g *UploadGate) hold(u *pictureUpload, size int) error {
	g.mu.Lock()
	defer g.mu.Unlock()
	if _, in := g.uploads[u]; !in {
		return ErrPicturesBusy
	}
	for g.held+size > uploadMemory {
		if !g.freeMemory(u) {
			return ErrPicturesBusy
		}
	}
	g.held += size
	u.held += size
	return nil
}

func (g *UploadGate) freeMemory(needy *pictureUpload) bool {
	bySource, byHousehold := map[any]int{}, map[uuid.UUID]int{}
	for u := range g.uploads {
		bySource[u.source()] += u.held
		byHousehold[u.household] += u.held
	}
	now := time.Now()
	// more says whether a holds more than b, or as much and slower.
	more := func(a, b *pictureUpload) (much, same bool) {
		if x, y := bySource[a.source()], bySource[b.source()]; x != y {
			return x > y, false
		}
		x, y := byHousehold[a.household], byHousehold[b.household]
		return x > y, x == y
	}
	var victim *pictureUpload
	for u := range g.uploads {
		if u.fixed || u.held == 0 {
			continue
		}
		if much, _ := more(u, needy); !much {
			continue
		}
		if victim == nil {
			victim = u
		} else if much, same := more(u, victim); much || same && u.speed(now) < victim.speed(now) {
			victim = u
		}
	}
	if victim == nil {
		return false
	}
	g.remove(victim)
	return true
}

// source is whom an upload counts for: its address, or its household when the
// address is not known.
func (u *pictureUpload) source() any {
	if u.address != "" {
		return u.address
	}
	return u.household
}

// remove takes the place and the memory of an upload away, and stops waiting
// for the rest of its file.
func (g *UploadGate) remove(u *pictureUpload) {
	g.release(u)
	delete(g.uploads, u)
	g.waiting = slices.DeleteFunc(g.waiting, func(w *pictureUpload) bool { return w == u })
	close(u.gone)
	if body, ok := u.from.(interface{ Interrupt() }); ok {
		body.Interrupt()
	}
}

func (g *UploadGate) release(u *pictureUpload) {
	g.held -= u.held
	u.held = 0
}

// leave gives everything back.
func (g *UploadGate) leave(u *pictureUpload) {
	g.mu.Lock()
	defer g.mu.Unlock()
	g.release(u)
	delete(g.uploads, u)
}

// InUse is how many pictures are being received, decoded or stored.
func (g *UploadGate) InUse() int {
	g.mu.Lock()
	defer g.mu.Unlock()
	return len(g.uploads)
}

// receive reads the file into memory, a chunk at a time.
func (g *UploadGate) receive(u *pictureUpload) (chunks [][]byte, err error) {
	size := 0
	var tooLarge *http.MaxBytesError
	for {
		if err := g.hold(u, uploadChunk); err != nil {
			return nil, err
		}
		chunk := make([]byte, uploadChunk)
		n := 0
		for n < len(chunk) && err == nil {
			var more int
			more, err = u.from.Read(chunk[n:])
			n += more
			g.arrived(u, more)
		}
		chunks = append(chunks, chunk[:n])
		size += n
		switch {
		case errors.As(err, &tooLarge) || size > picture.MaxBytes:
			return nil, ErrPictureTooLarge
		case errors.Is(err, io.EOF):
			return chunks, nil
		case err != nil && u.lostPlace():
			return nil, ErrPicturesBusy
		case err != nil:
			return nil, fmt.Errorf("%w: %w", ErrUploadInterrupted, err)
		}
	}
}

func (g *UploadGate) arrived(u *pictureUpload, n int) {
	g.mu.Lock()
	defer g.mu.Unlock()
	u.received += n
}

func (u *pictureUpload) lostPlace() bool {
	select {
	case <-u.gone:
		return true
	default:
		return false
	}
}

// decode makes the copies of the file when its turn comes, and not before: the
// next file is always one of the household, and the address, whose files took
// the decoder the least time lately. So those of a household whose files are
// slow to decode wait for each other, and not everyone for them.
func (g *UploadGate) decode(ctx context.Context, u *pictureUpload, chunks [][]byte) (picture.Copies, error) {
	g.mu.Lock()
	if _, in := g.uploads[u]; !in {
		g.mu.Unlock()
		return picture.Copies{}, ErrPicturesBusy
	}
	u.whole = true
	g.waiting = append(g.waiting, u)
	g.next()
	g.mu.Unlock()

	timer := time.NewTimer(decodeWait)
	defer timer.Stop()
	var err error
	select {
	case <-u.turn:
	case <-u.gone:
		err = ErrPicturesBusy
	case <-timer.C:
		err = ErrPicturesBusy
	case <-ctx.Done():
		err = ctx.Err()
	}
	if err != nil && !g.giveUpTurn(u) {
		return picture.Copies{}, err
	}
	start := time.Now()
	defer func() { g.decoded(u, time.Since(start)) }()
	if err != nil {
		return picture.Copies{}, err
	}
	file := slices.Concat(chunks...)
	clear(chunks)
	g.mu.Lock()
	g.release(u)
	g.mu.Unlock()
	return g.process(ctx, file)
}

// next gives the decoder to one of those that wait, when it is free.
func (g *UploadGate) next() {
	if g.decoding || len(g.waiting) == 0 {
		return
	}
	now := time.Now()
	cost := func(u *pictureUpload) time.Duration {
		return max(g.spent[u.household].left(now), g.spent[u.source()].left(now))
	}
	first := slices.MinFunc(g.waiting, func(a, b *pictureUpload) int { return int(cost(a) - cost(b)) })
	g.waiting = slices.DeleteFunc(g.waiting, func(u *pictureUpload) bool { return u == first })
	g.decoding, first.fixed = true, true
	close(first.turn)
}

// giveUpTurn stops waiting for the decoder. It reports true when the turn came
// at that very moment: the caller has the decoder, and must give it back.
func (g *UploadGate) giveUpTurn(u *pictureUpload) (came bool) {
	g.mu.Lock()
	defer g.mu.Unlock()
	g.waiting = slices.DeleteFunc(g.waiting, func(w *pictureUpload) bool { return w == u })
	return u.fixed
}

// decoded gives the decoder back, after that much work on the upload's file.
func (g *UploadGate) decoded(u *pictureUpload, took time.Duration) {
	g.mu.Lock()
	defer g.mu.Unlock()
	now := time.Now()
	for who, spent := range g.spent {
		if spent.left(now) < time.Millisecond {
			delete(g.spent, who)
		}
	}
	g.spent[u.household] = spentTime{g.spent[u.household].left(now) + took, now}
	if u.address != "" {
		g.spent[u.address] = spentTime{g.spent[u.address].left(now) + took, now}
	}
	g.decoding = false
	g.next()
}
