package service

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"sync"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/blob"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/picture"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a request about pictures is refused, besides ErrPlaceNotFound and
// ErrItemNotFound. The handler turns each into its answer; none of them is a
// failure of the server.
var (
	ErrPictureNotFound    = errors.New("there is no such picture in the household")
	ErrPictureTooLarge    = errors.New("the file is larger than a picture may be")
	ErrUploadInterrupted  = errors.New("the file did not arrive whole")
	ErrPicturesBusy       = errors.New("too many pictures are being added at once: try again")
	ErrPictureUnsupported = errors.New("the file is not a JPEG, a PNG or a still WebP")
	ErrPictureUnreadable  = errors.New("the picture file is damaged")
	ErrPictureTooBig      = errors.New("the picture has too many pixels")
	// ErrPictureFiles: the picture storage did not answer.
	ErrPictureFiles = errors.New("the picture storage failed")
)

// TooManyPicturesError refuses a picture to a household that has the most it
// can have.
type TooManyPicturesError struct{ Max int }

func (e *TooManyPicturesError) Error() string {
	return "the household already has the most pictures it can have"
}

const (
	// uploadsAtOnce is how many pictures the process receives at once, each in
	// memory (picture.MaxBytes at most), and uploadsPerHousehold how many of
	// them may be one household's.
	uploadsAtOnce       = 8
	uploadsPerHousehold = 3
	// decodeWait is how long a file waits to be decoded: one is at a time,
	// because it is what takes memory (picture.MaxDecodeMemory).
	decodeWait = 30 * time.Second
	// pictureFilesKept is how long the files of a picture whose row was never
	// written may stay, should the server stop before it erases them. It is
	// far longer than an upload can last.
	pictureFilesKept = time.Hour
	// pictureCleanUp is the time given to write down that files can go, even
	// when the request is over.
	pictureCleanUp = 10 * time.Second
)

// PictureService gives the places and the items of the signed-in member's
// household their pictures. Any member may do any of it.
type PictureService struct {
	Pictures store.PictureRepository
	Erasures store.PictureErasureRepository
	Places   store.PlaceRepository
	Items    store.ItemRepository
	Members  MemberHold
	// Files holds the two copies of each picture.
	Files blob.Store
	// Tx scopes the work to the context's tenant (the household transactor).
	Tx Transactor
	// IdentityTx runs what the list of files to erase needs.
	IdentityTx Transactor
	Now        func() time.Time
	// Events tells the household's open screens that the places or the items
	// changed. Nil publishes nothing.
	Events events.Publisher
	// Limiter limits the removals of one member: the PlaceService's own.
	// UploadLimiter limits the pictures one member sends. Nil limits nothing.
	Limiter, UploadLimiter *MemberLimiter
	// Gate bounds the pictures received at once.
	Gate *UploadGate
	// Max is the most pictures a household can have.
	Max int
}

// UploadGate bounds the pictures the process receives and decodes at once.
type UploadGate struct {
	mu         sync.Mutex
	all        int
	households map[uuid.UUID]int
	decoder    chan struct{}
	wait       time.Duration
}

func NewUploadGate() *UploadGate {
	return &UploadGate{households: map[uuid.UUID]int{}, decoder: make(chan struct{}, 1), wait: decodeWait}
}

// enter takes one of the places for an upload, or returns ErrPicturesBusy at
// once. The caller calls leave when the picture is stored or refused.
func (g *UploadGate) enter(household uuid.UUID) (leave func(), err error) {
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.all >= uploadsAtOnce || g.households[household] >= uploadsPerHousehold {
		return nil, ErrPicturesBusy
	}
	g.all++
	g.households[household]++
	return func() {
		g.mu.Lock()
		defer g.mu.Unlock()
		g.all--
		if g.households[household]--; g.households[household] == 0 {
			delete(g.households, household)
		}
	}, nil
}

// InUse is how many pictures are being received, decoded or stored.
func (g *UploadGate) InUse() int {
	g.mu.Lock()
	defer g.mu.Unlock()
	return g.all
}

// decode makes the copies of the file when its turn comes.
func (g *UploadGate) decode(ctx context.Context, file []byte) (picture.Copies, error) {
	timer := time.NewTimer(g.wait)
	defer timer.Stop()
	select {
	case g.decoder <- struct{}{}:
	case <-timer.C:
		return picture.Copies{}, ErrPicturesBusy
	case <-ctx.Done():
		return picture.Copies{}, ctx.Err()
	}
	defer func() { <-g.decoder }()
	return picture.Process(ctx, file)
}

// SetPlace gives a place, Home included, the picture in file, and erases the
// one it had. See set for what it refuses.
func (s *PictureService) SetPlace(ctx context.Context, id uuid.UUID, file io.Reader) (store.Place, error) {
	var place store.Place
	p, err := s.set(ctx, store.PictureOf{PlaceID: id}, file, func(ctx context.Context) error {
		var err error
		place, err = s.place(ctx, id)
		return err
	})
	if err != nil {
		return store.Place{}, err
	}
	place.Picture = &p
	return place, nil
}

// SetItem does for an item what SetPlace does for a place.
func (s *PictureService) SetItem(ctx context.Context, id uuid.UUID, file io.Reader) (store.Item, error) {
	var item store.Item
	p, err := s.set(ctx, store.PictureOf{ItemID: id}, file, func(ctx context.Context) error {
		var err error
		item, err = s.item(ctx, id)
		return err
	})
	if err != nil {
		return store.Item{}, err
	}
	item.Picture = &p
	return item, nil
}

func (s *PictureService) place(ctx context.Context, id uuid.UUID) (store.Place, error) {
	places, err := s.Places.List(ctx)
	if err != nil {
		return store.Place{}, err
	}
	for _, p := range places {
		if p.ID == id {
			return p, nil
		}
	}
	return store.Place{}, ErrPlaceNotFound
}

func (s *PictureService) item(ctx context.Context, id uuid.UUID) (store.Item, error) {
	item, err := s.Items.Get(ctx, id)
	return item, itemRefusal(err)
}

// set stores the picture in file for a place or an item, which find returns or
// refuses.
//
// Everything that can refuse the request without its file comes first: the
// member's limit (TooManyError), the uploads made at once (ErrPicturesBusy),
// then in the database whether there is such a thing and room for one more
// picture (TooManyPicturesError; replacing one needs no room). Only then is the
// file read, into memory and nowhere else. No database connection is held while
// it arrives, nor while it is decoded or stored.
//
// The files are written down as files to erase before they exist, and the
// transaction that adds the picture takes them off that list. So whatever stops
// the work in between, a refusal, the storage, the database or the end of the
// process, what was stored is erased (PictureEraser).
func (s *PictureService) set(ctx context.Context, of store.PictureOf, file io.Reader, find func(ctx context.Context) error) (store.Picture, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.Picture{}, errNotSignedIn
	}
	if err := allowed(s.UploadLimiter, id.MemberID, LimitPictures); err != nil {
		return store.Picture{}, err
	}
	leave, err := s.Gate.enter(id.HouseholdID)
	if err != nil {
		return store.Picture{}, err
	}
	defer leave()
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		if err := find(ctx); err != nil {
			return err
		}
		had, err := s.has(ctx, of)
		if err != nil || had {
			return err
		}
		return s.room(ctx)
	})
	if err != nil {
		return store.Picture{}, err
	}

	copies, err := s.receive(ctx, file)
	if err != nil {
		return store.Picture{}, err
	}
	pictureID, err := uuid.NewV7()
	if err != nil {
		return store.Picture{}, fmt.Errorf("picture id: %w", err)
	}
	p := store.Picture{ID: pictureID, Of: of, StorageKey: newStorageKey(), Width: copies.Width, Height: copies.Height}
	err = s.IdentityTx.Do(ctx, func(ctx context.Context) error {
		return s.Erasures.Plan(ctx, p.StorageKey, s.Now().Add(pictureFilesKept))
	})
	if err != nil {
		return store.Picture{}, fmt.Errorf("plan the picture's files: %w", err)
	}
	if err := s.keep(ctx, p, copies, find); err != nil {
		s.abandon(ctx, p.StorageKey)
		return store.Picture{}, err
	}
	s.publish(ctx, id, of)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "picture set", thingAttr(of), slog.Int(observability.KeyBytes, len(copies.Large)+len(copies.Small)))
	return p, nil
}

// receive reads the file and makes the copies. The file is garbage when it
// returns.
func (s *PictureService) receive(ctx context.Context, from io.Reader) (picture.Copies, error) {
	file, err := io.ReadAll(io.LimitReader(from, picture.MaxBytes+1))
	var tooLarge *http.MaxBytesError
	switch {
	case errors.As(err, &tooLarge) || err == nil && len(file) > picture.MaxBytes:
		return picture.Copies{}, ErrPictureTooLarge
	case err != nil:
		return picture.Copies{}, fmt.Errorf("%w: %w", ErrUploadInterrupted, err)
	}
	copies, err := s.Gate.decode(ctx, file)
	switch {
	case errors.Is(err, picture.ErrDecoderFault):
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "the picture decoder failed on a file", observability.Err(err))
		return picture.Copies{}, ErrPictureUnreadable
	case errors.Is(err, picture.ErrUnsupported):
		return picture.Copies{}, ErrPictureUnsupported
	case errors.Is(err, picture.ErrTooManyPixels):
		return picture.Copies{}, ErrPictureTooBig
	case errors.Is(err, picture.ErrUnreadable):
		return picture.Copies{}, ErrPictureUnreadable
	}
	return copies, err
}

// keep stores the files, then the picture in place of the one there was.
func (s *PictureService) keep(ctx context.Context, p store.Picture, copies picture.Copies, find func(ctx context.Context) error) error {
	for size, content := range map[blob.Size][]byte{blob.Large: copies.Large, blob.Small: copies.Small} {
		if err := s.Files.Put(ctx, blob.Name(p.StorageKey, size), content); err != nil {
			return fmt.Errorf("%w: %w", ErrPictureFiles, err)
		}
	}
	return s.change(ctx, func(ctx context.Context) error {
		if err := find(ctx); err != nil {
			return err
		}
		had, err := s.Pictures.Remove(ctx, p.Of)
		if err != nil {
			return err
		}
		if !had {
			if err := s.room(ctx); err != nil {
				return err
			}
		}
		err = s.Pictures.Create(ctx, p, s.Now().Truncate(time.Microsecond))
		if errors.Is(err, store.ErrPictureThingNotFound) {
			if p.Of.PlaceID != uuid.Nil {
				return ErrPlaceNotFound
			}
			return ErrItemNotFound
		}
		return err
	})
}

// change runs fn in one transaction under the household's lock on its places:
// no place, item or picture changes between what fn reads and what it writes.
func (s *PictureService) change(ctx context.Context, fn func(ctx context.Context) error) error {
	return s.Tx.Do(ctx, func(ctx context.Context) error {
		id, ok := auth.From(ctx)
		if !ok {
			return errNotSignedIn
		}
		if err := s.Places.Lock(ctx); errors.Is(err, store.ErrPlacesBusy) {
			return ErrPlacesBusy
		} else if err != nil {
			return err
		}
		// Keeps the write from racing the removal of the member.
		if err := s.Members.Hold(ctx, id.MemberID); errors.Is(err, store.ErrNotFound) {
			return auth.ErrNotSignedIn
		} else if err != nil {
			return err
		}
		return fn(ctx)
	})
}

func (s *PictureService) has(ctx context.Context, of store.PictureOf) (bool, error) {
	if of.ItemID != uuid.Nil {
		pictures, err := s.Pictures.OfItems(ctx, []uuid.UUID{of.ItemID})
		return len(pictures) > 0, err
	}
	pictures, err := s.Pictures.OfPlaces(ctx)
	_, had := pictures[of.PlaceID]
	return had, err
}

// room refuses one more picture to a household that has the most.
func (s *PictureService) room(ctx context.Context) error {
	count, err := s.Pictures.Count(ctx)
	if err == nil && count >= s.Max {
		return &TooManyPicturesError{Max: s.Max}
	}
	return err
}

// abandon makes the files of a picture that was not added due to be erased,
// even when the request is over. When it cannot, they stay planned and go
// after pictureFilesKept. The database ignores it for files that a picture did
// take, which is what an unknown commit can leave.
func (s *PictureService) abandon(ctx context.Context, key string) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), pictureCleanUp)
	defer cancel()
	err := s.IdentityTx.Do(ctx, func(ctx context.Context) error { return s.Erasures.Abandon(ctx, key) })
	if err != nil {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "the files of a picture that was not added will be erased later", observability.Err(err))
	}
}

// RemovePlace takes the picture of a place away; none is no error. Its files
// are erased by the next run of PictureEraser.
func (s *PictureService) RemovePlace(ctx context.Context, id uuid.UUID) error {
	return s.remove(ctx, store.PictureOf{PlaceID: id}, func(ctx context.Context) error {
		_, err := s.place(ctx, id)
		return err
	})
}

// RemoveItem does for an item what RemovePlace does for a place.
func (s *PictureService) RemoveItem(ctx context.Context, id uuid.UUID) error {
	return s.remove(ctx, store.PictureOf{ItemID: id}, func(ctx context.Context) error {
		_, err := s.item(ctx, id)
		return err
	})
}

func (s *PictureService) remove(ctx context.Context, of store.PictureOf, find func(ctx context.Context) error) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	if err := allowed(s.Limiter, id.MemberID, LimitPlaceWrites); err != nil {
		return err
	}
	var had bool
	err := s.change(ctx, func(ctx context.Context) error {
		if err := find(ctx); err != nil {
			return err
		}
		var err error
		had, err = s.Pictures.Remove(ctx, of)
		return err
	})
	if err != nil || !had {
		return err
	}
	s.publish(ctx, id, of)
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "picture removed", thingAttr(of))
	return nil
}

func (s *PictureService) publish(ctx context.Context, id auth.Identity, of store.PictureOf) {
	if s.Events == nil {
		return
	}
	message := events.Message{Type: events.TypePlacesChanged}
	if of.ItemID != uuid.Nil {
		message.Type = events.TypeItemsChanged
	}
	s.Events.Publish(ctx, events.ToHousehold(id.HouseholdID), message)
}

// Get returns a picture of the household, ErrPictureNotFound for any other.
func (s *PictureService) Get(ctx context.Context, id uuid.UUID) (store.Picture, error) {
	if _, ok := auth.From(ctx); !ok {
		return store.Picture{}, errNotSignedIn
	}
	var p store.Picture
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		p, err = s.Pictures.Get(ctx, id)
		if errors.Is(err, store.ErrNotFound) {
			return ErrPictureNotFound
		}
		return err
	})
	return p, err
}

// File returns one copy of a picture Get returned. One whose file is missing
// is ErrPictureNotFound: the screen shows none, and the log says why. It is
// ErrPictureFiles when the storage does not answer.
func (s *PictureService) File(ctx context.Context, p store.Picture, size blob.Size) ([]byte, error) {
	content, err := s.Files.Get(ctx, blob.Name(p.StorageKey, size))
	switch {
	case errors.Is(err, blob.ErrNotFound):
		// Also what a member who opens a picture as another removes it sees.
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelWarn, "a picture has no file in the storage", thingAttr(p.Of))
		return nil, ErrPictureNotFound
	case err != nil:
		return nil, fmt.Errorf("%w: %w", ErrPictureFiles, err)
	}
	return content, nil
}

func thingAttr(of store.PictureOf) slog.Attr {
	if of.ItemID != uuid.Nil {
		return slog.String(observability.KeyItemID, of.ItemID.String())
	}
	return slog.String(observability.KeyPlaceID, of.PlaceID.String())
}

// newStorageKey is 128 random bits: nothing of a request, and nothing that
// tells whose picture it is.
func newStorageKey() string {
	key := make([]byte, 16)
	_, _ = rand.Read(key) // never fails
	return hex.EncodeToString(key)
}

// erasuresAtOnce is how many pictures the eraser takes off the list at a time.
const erasuresAtOnce = 50

// PictureErasureInterval is how often PictureEraser looks for files to erase:
// a picture's files are gone within about this time of the picture.
const PictureErasureInterval = time.Minute

// PictureEraser erases the files of the pictures that are gone, and tries
// again until the storage has done it.
type PictureEraser struct {
	Erasures store.PictureErasureRepository
	// Tx is the identity transactor: files to erase belong to no household.
	Tx       Transactor
	Files    blob.Store
	Now      func() time.Time
	Interval time.Duration
	Metrics  *observability.PictureErasureMetrics
}

// Run runs the job now, then on its interval, until ctx is cancelled.
func (e PictureEraser) Run(ctx context.Context) {
	log := observability.FromContext(ctx)
	log.LogAttrs(ctx, slog.LevelDebug, "picture erasure job started", observability.Millis(observability.KeyIntervalMS, e.Interval))
	defer log.LogAttrs(ctx, slog.LevelDebug, "picture erasure job stopped")
	ticker := time.NewTicker(e.Interval)
	defer ticker.Stop()
	for {
		// A panic ends this run alone: the next tick runs again.
		observability.Guard(ctx, func() { e.RunOnce(ctx) })
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// RunOnce erases everything that is due, and logs what it did.
func (e PictureEraser) RunOnce(ctx context.Context) {
	log := observability.FromContext(ctx)
	erased, failed := 0, 0
	var failure error
	for {
		keys, err := e.take(ctx)
		if err != nil {
			if ctx.Err() == nil {
				log.LogAttrs(ctx, slog.LevelError, "looking for picture files to erase failed", observability.Err(err))
			}
			break
		}
		for _, key := range keys {
			if err := e.erase(ctx, key); err != nil {
				failed++
				failure = err
				continue
			}
			erased++
		}
		if len(keys) < erasuresAtOnce || ctx.Err() != nil {
			break
		}
	}
	if e.Metrics != nil {
		e.Metrics.RecordRun(erased, failed)
	}
	if erased > 0 {
		log.LogAttrs(ctx, slog.LevelInfo, "picture files erased", slog.Int(observability.KeyCount, erased))
	}
	if failed > 0 && ctx.Err() == nil { // otherwise the server is stopping: whatever failed, failed because of it
		log.LogAttrs(ctx, slog.LevelWarn, "picture files not erased: will try again", slog.Int(observability.KeyCount, failed), observability.Err(failure))
	}
}

func (e PictureEraser) take(ctx context.Context) (keys []string, err error) {
	err = e.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		keys, err = e.Erasures.Take(ctx, e.Now(), erasuresAtOnce)
		return err
	})
	return keys, err
}

func (e PictureEraser) erase(ctx context.Context, key string) error {
	for _, size := range blob.Sizes {
		if err := e.Files.Delete(ctx, blob.Name(key, size)); err != nil {
			return err
		}
	}
	return e.Tx.Do(ctx, func(ctx context.Context) error { return e.Erasures.Erased(ctx, key) })
}
