package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/google/uuid"
	"golang.org/x/text/cases"
	"golang.org/x/text/language"
	"golang.org/x/text/unicode/norm"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a request about places is refused. The handler turns each into its
// answer; none of them is a failure of the server.
var (
	ErrPlaceNameBlank    = errors.New("the place name is empty once trimmed, or shows no visible character")
	ErrPlaceNameTooLong  = errors.New("the place name is longer than 40 characters")
	ErrPlaceNameUnusable = errors.New("the place name holds control, separator or invisible formatting characters")
	ErrPlacesBusy        = errors.New("the household's places are being changed by other requests: try again")
	ErrPlaceNameTaken    = errors.New("another place inside the same parent has this name")
	ErrTooManyPlaces     = errors.New("the household already has the most places it can have")
	ErrPlacesChanged     = errors.New("the list is not exactly the places inside the parent")
	ErrPlaceNotFound     = errors.New("there is no such place in the household")
	ErrParentNotFound    = errors.New("the parent is not a place of the household")
	ErrPlaceTooDeep      = errors.New("a path would be longer than 10 places")
	ErrPlaceInsideItself = errors.New("a place cannot go into itself or a place inside it")
	ErrHomeIsFixed       = errors.New("home cannot be moved or deleted")
	ErrMovedUpNameTaken  = errors.New("a place that would move up has the name of a place there")
)

const (
	// MaxPlaces is the most places a household can have, Home included.
	MaxPlaces = 2000
	// maxPlaceNameChars is the longest place name, in characters.
	maxPlaceNameChars = 40
)

// PlaceService lists, adds, renames, moves, orders and deletes the places of
// the signed-in member's household. Any member may do any of it.
type PlaceService struct {
	Places store.PlaceRepository
	// Pictures says which places have a picture. Nil shows none.
	Pictures store.PictureRepository
	Members  MemberHold
	// Tasks is the household's lock on its tasks. Deleting a place moves its
	// tasks, which writes their rows, so it takes that lock first, in the
	// order every task change takes it (see TaskService.lock). Nil takes none.
	Tasks TasksLock
	// Tx scopes the work to the context's tenant (the household transactor).
	Tx  Transactor
	Now func() time.Time
	// Events tells the household's open screens that the places changed. Nil
	// publishes nothing.
	Events events.Publisher
	// Limiter limits the writes of one member (every operation but List). The
	// changes to items take from the same one.
	// Nil limits nothing.
	Limiter *MemberLimiter
}

// newHomeName is the name Home starts with for a household created in the
// language, and its key.
func newHomeName(lang string) (name, key string, err error) {
	return cleanPlaceName(i18n.Render(language.Make(lang), i18n.PlaceHomeName, nil))
}

// TasksLock is the household's lock on its tasks (store.TaskRepository's
// Lock).
type TasksLock interface {
	Lock(ctx context.Context) error
}

// placeTree is a household's places as they stand under the lock.
type placeTree struct {
	byID map[uuid.UUID]store.Place
	// inside holds the places directly inside each place, in order.
	inside map[uuid.UUID][]store.Place
	home   store.Place
}

// errNoHome: a household without its Home, which no code path makes.
var errNoHome = errors.New("the household has no Home")

func newPlaceTree(places []store.Place) (placeTree, error) {
	t := placeTree{byID: make(map[uuid.UUID]store.Place, len(places)), inside: map[uuid.UUID][]store.Place{}}
	found := false
	for _, p := range places {
		t.byID[p.ID] = p
		if p.ParentID == nil {
			t.home, found = p, true
			continue
		}
		t.inside[*p.ParentID] = append(t.inside[*p.ParentID], p)
	}
	if !found {
		return placeTree{}, errNoHome
	}
	return t, nil
}

// walk returns the place and everything inside it: each place, then what is
// inside it, in order.
func (t placeTree) walk(p store.Place) []store.Place {
	out := []store.Place{p}
	for _, c := range t.inside[p.ID] {
		out = append(out, t.walk(c)...)
	}
	return out
}

// depth is how many places the path from Home to the place has, both
// included.
func (t placeTree) depth(p store.Place) int {
	n := 1
	for p.ParentID != nil {
		p = t.byID[*p.ParentID]
		n++
	}
	return n
}

// height is how many levels the place spans: 1 when nothing is inside it.
func (t placeTree) height(p store.Place) int {
	below := 0
	for _, c := range t.inside[p.ID] {
		below = max(below, t.height(c))
	}
	return 1 + below
}

// holds reports whether id is the place outer or somewhere inside it.
func (t placeTree) holds(outer, id uuid.UUID) bool {
	for p, ok := t.byID[id]; ok; p, ok = t.byID[*p.ParentID] {
		if p.ID == outer {
			return true
		}
		if p.ParentID == nil {
			return false
		}
	}
	return false
}

// nameTaken reports whether a place directly inside parent has the key,
// leaving out the place except.
func (t placeTree) nameTaken(parent uuid.UUID, key string, except uuid.UUID) bool {
	for _, p := range t.inside[parent] {
		if p.ID != except && p.NameKey == key {
			return true
		}
	}
	return false
}

// read is the tree as it is now.
func (s *PlaceService) read(ctx context.Context) (placeTree, error) {
	places, err := s.Places.List(ctx)
	if err != nil {
		return placeTree{}, err
	}
	if s.Pictures != nil {
		pictures, err := s.Pictures.OfPlaces(ctx)
		if err != nil {
			return placeTree{}, err
		}
		for i, p := range places {
			if picture, ok := pictures[p.ID]; ok {
				places[i].Picture = &picture
			}
		}
	}
	return newPlaceTree(places)
}

// List returns the household's places: Home, then each place followed by
// everything inside it, in the household's order.
func (s *PlaceService) List(ctx context.Context) ([]store.Place, error) {
	if _, ok := auth.From(ctx); !ok {
		return nil, errNotSignedIn
	}
	var places []store.Place
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		tree, err := s.read(ctx)
		if err != nil {
			return err
		}
		places = tree.walk(tree.home)
		return nil
	})
	return places, err
}

// change is what every write has in common: the member, their limit, then one
// transaction in which fn is given the tree as it stands under the
// household's lock on its places. No other change to the places happens
// until the transaction ends, so what fn checks is still true when it
// writes. fn returns whether it changed something; the open screens are told
// after the commit when it did. An invalid request (nil when it is not) is
// refused before the transaction, and counts against the limit.
func (s *PlaceService) change(ctx context.Context, tasksToo bool, invalid error, fn func(ctx context.Context, tree placeTree, member uuid.UUID, now time.Time) (bool, error)) (bool, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return false, errNotSignedIn
	}
	if err := s.allow(id.MemberID); err != nil {
		return false, err
	}
	if invalid != nil {
		return false, invalid
	}
	var changed bool
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		if err := s.lock(ctx, tasksToo); err != nil {
			return err
		}
		// Keeps the write from racing the removal of the member.
		if err := s.Members.Hold(ctx, id.MemberID); errors.Is(err, store.ErrNotFound) {
			return auth.ErrNotSignedIn
		} else if err != nil {
			return err
		}
		tree, err := s.read(ctx)
		if err != nil {
			return err
		}
		// To the microsecond, the precision the database keeps.
		changed, err = fn(ctx, tree, id.MemberID, s.Now().Truncate(time.Microsecond))
		return placeRefusal(err)
	})
	if err != nil {
		return false, err
	}
	if changed && s.Events != nil {
		// After the commit, to the screen that made the change too. It
		// carries nothing: a screen reads the tree again, so what it shows
		// follows the last commit, whatever order the messages arrive in.
		s.Events.Publish(ctx, events.ToHousehold(id.HouseholdID), events.Message{Type: events.TypePlacesChanged})
	}
	return changed, nil
}

// lock takes the household's lock on its places and, when asked, the one on
// its tasks after it. Waiting too long for either is ErrPlacesBusy.
func (s *PlaceService) lock(ctx context.Context, tasksToo bool) error {
	if err := s.Places.Lock(ctx); errors.Is(err, store.ErrPlacesBusy) {
		return ErrPlacesBusy
	} else if err != nil {
		return err
	}
	if !tasksToo || s.Tasks == nil {
		return nil
	}
	err := s.Tasks.Lock(ctx)
	if errors.Is(err, store.ErrTasksBusy) {
		return ErrPlacesBusy
	}
	return err
}

// allow takes one write from the member's bucket.
func (s *PlaceService) allow(member uuid.UUID) error {
	return allowed(s.Limiter, member, LimitPlaceWrites)
}

// allowed takes one request from the member's bucket; a nil limiter limits
// nothing.
func allowed(limiter *MemberLimiter, member uuid.UUID, limit string) error {
	if limiter == nil {
		return nil
	}
	if ok, retry := limiter.Allow(member); !ok {
		return &TooManyError{Limit: limit, RetryAfter: retry}
	}
	return nil
}

// placeRefusal maps what the database refused to the rule it holds. The
// checks made on the tree come first; this is what a member sees should one
// ever miss something.
func placeRefusal(err error) error {
	switch {
	case errors.Is(err, store.ErrPlaceNameTaken):
		return ErrPlaceNameTaken
	case errors.Is(err, store.ErrPlaceParentNotFound):
		return ErrParentNotFound
	case errors.Is(err, store.ErrPlaceTooDeep):
		return ErrPlaceTooDeep
	case errors.Is(err, store.ErrPlaceInsideItself):
		return ErrPlaceInsideItself
	case errors.Is(err, store.ErrHomeIsFixed):
		return ErrHomeIsFixed
	case errors.Is(err, store.ErrNotFound):
		return ErrPlaceNotFound
	}
	return err
}

// Create adds a place inside parent, last. It refuses a name that is not a
// place name (ErrPlaceNameBlank, ErrPlaceNameTooLong, ErrPlaceNameUnusable),
// a parent that is not the household's (ErrParentNotFound), a household that
// has MaxPlaces already (ErrTooManyPlaces), a path longer than
// store.MaxPlaceDepth (ErrPlaceTooDeep) and a name a place there has,
// ignoring case (ErrPlaceNameTaken).
func (s *PlaceService) Create(ctx context.Context, parent uuid.UUID, name string) (store.Place, error) {
	name, key, nameErr := cleanPlaceName(name)
	placeID, err := uuid.NewV7()
	if err != nil {
		return store.Place{}, fmt.Errorf("place id: %w", err)
	}
	var place store.Place
	var count int
	_, err = s.change(ctx, false, nameErr, func(ctx context.Context, tree placeTree, _ uuid.UUID, now time.Time) (bool, error) {
		in, ok := tree.byID[parent]
		switch {
		case !ok:
			return false, ErrParentNotFound
		case len(tree.byID) >= MaxPlaces:
			return false, ErrTooManyPlaces
		case tree.depth(in)+1 > store.MaxPlaceDepth:
			return false, ErrPlaceTooDeep
		case tree.nameTaken(parent, key, uuid.Nil):
			return false, ErrPlaceNameTaken
		}
		var err error
		place, err = s.Places.Create(ctx, store.NewPlace{ID: placeID, ParentID: parent, Name: name, NameKey: key, CreatedAt: now})
		count = len(tree.byID) + 1
		return true, err
	})
	if err != nil {
		return store.Place{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "place added",
		slog.String(observability.KeyPlaceID, place.ID.String()), slog.Int(observability.KeyCount, count))
	return place, nil
}

// Rename changes a place's name, Home's too, under the rules of Create's
// names. A place may take its own name in another case. A place that is not
// the household's is ErrPlaceNotFound.
func (s *PlaceService) Rename(ctx context.Context, placeID uuid.UUID, name string) (store.Place, error) {
	name, key, nameErr := cleanPlaceName(name)
	var place store.Place
	_, err := s.change(ctx, false, nameErr, func(ctx context.Context, tree placeTree, _ uuid.UUID, now time.Time) (bool, error) {
		old, ok := tree.byID[placeID]
		if !ok {
			return false, ErrPlaceNotFound
		}
		if old.ParentID != nil && tree.nameTaken(*old.ParentID, key, placeID) {
			return false, ErrPlaceNameTaken
		}
		var err error
		place, err = s.Places.Rename(ctx, placeID, name, key, now)
		place.Picture = old.Picture
		return true, err
	})
	if err != nil {
		return store.Place{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "place renamed",
		slog.String(observability.KeyPlaceID, place.ID.String()))
	return place, nil
}

// Move puts a place, with everything inside it, last inside another. Its
// tasks stay with it. Moving it to the parent it has changes nothing. It
// refuses Home (ErrHomeIsFixed), a parent that is not the household's
// (ErrParentNotFound), the place itself or a place inside it
// (ErrPlaceInsideItself), a path longer than store.MaxPlaceDepth, counting
// what is inside the place (ErrPlaceTooDeep), and a parent that already
// holds its name (ErrPlaceNameTaken).
func (s *PlaceService) Move(ctx context.Context, placeID, parent uuid.UUID) (store.Place, error) {
	var place store.Place
	changed, err := s.change(ctx, false, nil, func(ctx context.Context, tree placeTree, _ uuid.UUID, now time.Time) (bool, error) {
		old, ok := tree.byID[placeID]
		if !ok {
			return false, ErrPlaceNotFound
		}
		if old.ParentID == nil {
			return false, ErrHomeIsFixed
		}
		to, ok := tree.byID[parent]
		switch {
		case !ok:
			return false, ErrParentNotFound
		case *old.ParentID == parent:
			place = old
			return false, nil
		case tree.holds(placeID, parent):
			return false, ErrPlaceInsideItself
		case tree.depth(to)+tree.height(old) > store.MaxPlaceDepth:
			return false, ErrPlaceTooDeep
		case tree.nameTaken(parent, old.NameKey, placeID):
			return false, ErrPlaceNameTaken
		}
		var err error
		place, err = s.Places.Move(ctx, placeID, parent, now)
		place.Picture = old.Picture
		return true, err
	})
	if err != nil {
		return store.Place{}, err
	}
	if changed {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "place moved",
			slog.String(observability.KeyPlaceID, place.ID.String()))
	}
	return place, nil
}

// Delete deletes a place. The places directly inside it take its spot, one
// level up; its items go to the place that held it, and its tasks too, or to
// no place when it is a room. It refuses Home (ErrHomeIsFixed), and a place holding one whose name
// another place one level up already has (ErrMovedUpNameTaken). A place that
// is not the household's is ErrPlaceNotFound.
func (s *PlaceService) Delete(ctx context.Context, placeID uuid.UUID) error {
	_, err := s.change(ctx, true, nil, func(ctx context.Context, tree placeTree, member uuid.UUID, now time.Time) (bool, error) {
		old, ok := tree.byID[placeID]
		if !ok {
			return false, ErrPlaceNotFound
		}
		if old.ParentID == nil {
			return false, ErrHomeIsFixed
		}
		for _, c := range tree.inside[placeID] {
			if tree.nameTaken(*old.ParentID, c.NameKey, placeID) {
				return false, ErrMovedUpNameTaken
			}
		}
		err := s.Places.Delete(ctx, placeID, member, now)
		if errors.Is(err, store.ErrPlaceNameTaken) {
			return false, ErrMovedUpNameTaken
		}
		return true, err
	})
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "place deleted",
		slog.String(observability.KeyPlaceID, placeID.String()))
	return nil
}

// Reorder puts the places directly inside parent in the order given, which
// must hold each of them once; otherwise nothing changes and the answer is
// ErrPlacesChanged (a place was added, moved or deleted since the caller
// read the list). A parent that is not the household's is ErrPlaceNotFound.
func (s *PlaceService) Reorder(ctx context.Context, parent uuid.UUID, order []uuid.UUID) ([]store.Place, error) {
	var places []store.Place
	_, err := s.change(ctx, false, nil, func(ctx context.Context, tree placeTree, _ uuid.UUID, now time.Time) (bool, error) {
		if _, ok := tree.byID[parent]; !ok {
			return false, ErrPlaceNotFound
		}
		if !samePlaces(tree.inside[parent], order) {
			return false, ErrPlacesChanged
		}
		if err := s.Places.Reorder(ctx, parent, order, now); err != nil {
			return false, err
		}
		tree, err := s.read(ctx)
		places = tree.inside[parent]
		return true, err
	})
	if err != nil {
		return nil, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "places reordered",
		slog.String(observability.KeyPlaceID, parent.String()), slog.Int(observability.KeyCount, len(places)))
	return places, nil
}

// samePlaces reports whether order lists every place of current, once each.
func samePlaces(current []store.Place, order []uuid.UUID) bool {
	if len(current) != len(order) {
		return false
	}
	have := make(map[uuid.UUID]struct{}, len(current))
	for _, p := range current {
		have[p.ID] = struct{}{}
	}
	for _, id := range order {
		if _, ok := have[id]; !ok {
			return false
		}
		delete(have, id) // a second mention of the same place is not in the set any more
	}
	return len(have) == 0
}

// cleanPlaceName returns a place name ready to store, and its key. The name
// follows the rule of every one-line text members type (cleanLine): it is
// normalised, its spaces unified and trimmed, then must be 1 to 40
// characters with at least one visible one, and hold no control character,
// line or paragraph separator, or invisible character, at its ends as
// anywhere (only spaces are trimmed, never a control character).
//
// The key is what the uniqueness rule compares, inside one parent, and does not
// depend on the database's locale. It is built in this order: the name is
// already NFC, so canonically equivalent spellings are the same string; every
// default-ignorable code point is removed, so that a joiner or selector
// hidden in a name cannot make it differ from the name without it; the rest
// is case folded (Unicode full case folding); and the result is normalised to
// NFC again, because folding and the removals can leave text that is not.
// "Écurie", "ÉCURIE" and a name typed with a combining accent are one name,
// and so are "Kitchen" and "Kit" + ZWNJ + "chen". Anything that computes the
// key again must follow the same order.
func cleanPlaceName(name string) (clean, key string, err error) {
	name, problem := cleanLine(name, maxPlaceNameChars)
	switch problem {
	case lineBlank:
		return "", "", ErrPlaceNameBlank
	case lineTooLong:
		return "", "", ErrPlaceNameTooLong
	case lineUnusable:
		return "", "", ErrPlaceNameUnusable
	}
	// A new caser each time: a cases.Caser keeps state and is not safe to share.
	key = norm.NFC.String(cases.Fold().String(stripIgnorable(name)))
	if key == "" { // cannot happen with a visible character; the index must never see it
		return "", "", ErrPlaceNameBlank
	}
	return name, key, nil
}
