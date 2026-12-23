package service

import (
	"cmp"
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
	// uploadsPerNetwork are how many may be one household's, and may come from
	// one network (see networkOf).
	uploadsAtOnce       = 100
	uploadsPerHousehold = 3
	uploadsPerNetwork   = 8
	// uploadMemory is the most bytes of files held at once, the one being
	// decoded aside.
	uploadMemory = 100_000_000
	// uploadChunk is how much memory an upload takes at a time.
	uploadChunk = 64 << 10
	// uploadGrace is how long an upload keeps its place whatever its speed, and
	// uploadSlow the speed below which it may then lose it: the largest file
	// would take longer than the three minutes a request has by default.
	uploadGrace = 10 * time.Second
	uploadSlow  = 56_000
	// decodeWait is how long a file waits to be decoded: one is at a time,
	// because it is what takes memory (picture.MaxDecodeMemory).
	decodeWait = 60 * time.Second
	// decodeMemory is how fast the time spent on the files of a household is
	// forgotten: half of it in this time.
	decodeMemory = time.Minute
)

// UploadGate shares out what pictures cost while they are added: places,
// memory and the one decoder. When something runs out, the network that has the
// most of it gives some back, and not whoever comes last.
//
// What someone can do to an honest member's upload, the only one of its network,
// with any number of households, from M other networks:
//   - memory: nothing, while the file is smaller than uploadMemory/(M+1). As
//     long as the memory is full and the file holds less than that, one of the M
//     holds more, and gives way. The largest file passes for M up to 8, one of
//     4 MB for M up to 23.
//   - places: not take the one it has, while M is below uploadsAtOnce: another
//     network has more, or would have. Nor keep it from getting one, unless
//     every file of the networks that have two is decoded or being stored.
//   - the decoder: make it wait for the file being decoded and, when no file of
//     its network was decoded lately, for about one of each of the M. It is
//     refused after decodeWait.
//
// So one person with one IPv4 address, one IPv6 /48 or both, who has 16 places
// at most, stops no upload from elsewhere. The networks of other members count in M like those of an
// attacker. Behind the same address as the attacker, a member shares the places
// of that network: there, a household with two more gives way, then a slow file.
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
	// spent is the time the decoder worked lately, by household and by network.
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
	network   string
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
	u := &pictureUpload{
		household: household, network: networkOf(ctx, household), from: from, start: time.Now(),
		turn: make(chan struct{}), gone: make(chan struct{}),
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	places := g.shares(func(*pictureUpload) int { return 1 })
	if places.household[household] >= uploadsPerHousehold {
		return nil, ErrPicturesBusy
	}
	// A place taken from another network leaves it no fewer than the newcomer's
	// gets, or was slow and one of the largest share there is.
	full, networkFull := len(g.uploads) >= uploadsAtOnce, places.network[u.network] >= uploadsPerNetwork
	if full || networkFull {
		among := func(o *pictureUpload) bool { return !networkFull || o.network == u.network }
		victim := g.largest(u, places, 1, among)
		if victim == nil {
			victim = g.tooSlow(u, places, among)
		}
		if victim == nil {
			return nil, ErrPicturesBusy
		}
		g.remove(victim)
	}
	g.uploads[u] = struct{}{}
	return u, nil
}

// networkOf is whom an upload counts for: its IPv4 address or, for IPv6, the
// /48 network, because one subscriber usually has every address of one. It is
// the household itself when the address is not known.
func networkOf(ctx context.Context, household uuid.UUID) string {
	address := clientaddr.From(ctx)
	if network := clientaddr.NetworkKey(address); network != "" {
		return network
	}
	if !address.IsValid() {
		return household.String()
	}
	return clientaddr.Key(address)
}

// shares is how much of something each network and each household has.
type shares struct {
	network   map[string]int
	household map[uuid.UUID]int
}

func (g *UploadGate) shares(of func(*pictureUpload) int) shares {
	s := shares{map[string]int{}, map[uuid.UUID]int{}}
	for u := range g.uploads {
		s.network[u.network] += of(u)
		s.household[u.household] += of(u)
	}
	return s
}

// largest is the upload that must give way to the needy one: of the network
// that has the most, its household that has the most, and there the slowest. It
// is nil when no network has more than the needy one's, by more than the
// margin, and no household of its own network has more than its household.
func (g *UploadGate) largest(needy *pictureUpload, has shares, margin int, among func(*pictureUpload) bool) *pictureUpload {
	now := time.Now()
	var victim *pictureUpload
	for u := range g.uploads {
		if u.fixed || !among(u) {
			continue
		}
		more := has.network[u.network] > has.network[needy.network]+margin
		if u.network == needy.network {
			more = has.household[u.household] > has.household[needy.household]+margin
		}
		if more && (victim == nil || cmp.Or(
			cmp.Compare(has.network[u.network], has.network[victim.network]),
			cmp.Compare(has.household[u.household], has.household[victim.household]),
			cmp.Compare(victim.speed(now), u.speed(now)),
		) > 0) {
			victim = u
		}
	}
	return victim
}

// tooSlow is the slowest upload that could not bring a large file in time, once
// it had its grace. One of another network is spared while any network has more
// places than its own, or the needy one's would then have.
func (g *UploadGate) tooSlow(needy *pictureUpload, places shares, among func(*pictureUpload) bool) *pictureUpload {
	now := time.Now()
	most := places.network[needy.network] + 1
	for _, has := range places.network {
		most = max(most, has)
	}
	var victim *pictureUpload
	for u := range g.uploads {
		if u.network != needy.network && places.network[u.network] < most {
			continue
		}
		speed := u.speed(now)
		if u.fixed || u.household == needy.household || !among(u) || speed >= uploadSlow || now.Sub(u.start) < uploadGrace {
			continue
		}
		if victim == nil || speed < victim.speed(now) {
			victim = u
		}
	}
	return victim
}

// speed is in bytes a second since the start; that of a whole file is beyond
// any other.
func (u *pictureUpload) speed(now time.Time) float64 {
	if u.whole {
		return math.Inf(1)
	}
	return float64(u.received) / max(now.Sub(u.start), time.Millisecond).Seconds()
}

// hold gives the upload more memory. When there is none left, whoever holds the
// most gives up a file.
func (g *UploadGate) hold(u *pictureUpload, size int) error {
	g.mu.Lock()
	defer g.mu.Unlock()
	if _, in := g.uploads[u]; !in {
		return ErrPicturesBusy
	}
	for g.held+size > uploadMemory {
		held := g.shares(func(o *pictureUpload) int { return o.held })
		victim := g.largest(u, held, 0, func(o *pictureUpload) bool { return o.held > 0 })
		if victim == nil {
			return ErrPicturesBusy
		}
		g.remove(victim)
	}
	g.held += size
	u.held += size
	return nil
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
// next file is always one of the network whose files took the decoder the least
// time lately and, within it, of the household. So those of a household whose
// files are slow to decode wait for each other, and not everyone for them.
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
	return g.process(ctx, file)
}

// next gives the decoder to one of those that wait, when it is free.
func (g *UploadGate) next() {
	if g.decoding || len(g.waiting) == 0 {
		return
	}
	now := time.Now()
	first := slices.MinFunc(g.waiting, func(a, b *pictureUpload) int {
		return cmp.Or(
			cmp.Compare(g.spent[a.network].left(now), g.spent[b.network].left(now)),
			cmp.Compare(g.spent[a.household].left(now), g.spent[b.household].left(now)),
		)
	})
	g.waiting = slices.DeleteFunc(g.waiting, func(u *pictureUpload) bool { return u == first })
	g.decoding, first.fixed = true, true
	g.release(first) // its file is the decoder's now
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
	g.spent[u.network] = spentTime{g.spent[u.network].left(now) + took, now}
	g.decoding = false
	g.next()
}
