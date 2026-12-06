package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"golang.org/x/text/cases"
	"golang.org/x/text/unicode/norm"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a request about rooms is refused. The handler turns each into its
// answer; none of them is a failure of the server.
var (
	ErrRoomNameBlank    = errors.New("the room name is empty once trimmed, or shows no visible character")
	ErrRoomNameTooLong  = errors.New("the room name is longer than 40 characters")
	ErrRoomNameUnusable = errors.New("the room name holds control, separator or invisible formatting characters")
	ErrRoomsBusy        = errors.New("the household's rooms are being changed by other requests: try again")
	ErrRoomNameTaken    = errors.New("another room of the household has this name")
	ErrTooManyRooms     = errors.New("the household already has the most rooms it can have")
	ErrRoomsChanged     = errors.New("the list is not exactly the household's current rooms")
	ErrRoomNotFound     = errors.New("there is no such room in the household")
)

const (
	// MaxRooms is the most rooms a household can have.
	MaxRooms = 100
	// maxRoomNameChars is the longest room name, in characters.
	maxRoomNameChars = 40
)

// RoomService lists, adds, renames, reorders and removes the rooms of the
// signed-in member's household. Any member may do any of it.
type RoomService struct {
	Rooms store.RoomRepository
	// Tx scopes the work to the context's tenant (the household transactor).
	Tx  Transactor
	Now func() time.Time
	// Events tells the household's open screens that the rooms changed. Nil
	// publishes nothing.
	Events events.Publisher
	// Limiter limits the writes of one member (every operation but List).
	// Nil limits nothing.
	Limiter *MemberLimiter
}

// allow takes one write from the member's bucket.
func (s *RoomService) allow(member uuid.UUID) error {
	if s.Limiter == nil {
		return nil
	}
	if ok, retry := s.Limiter.Allow(member); !ok {
		return &TooManyError{Limit: LimitRoomWrites, RetryAfter: retry}
	}
	return nil
}

// lock takes the household's lock on its rooms, mapping a wait that ran out.
func (s *RoomService) lock(ctx context.Context) error {
	err := s.Rooms.Lock(ctx)
	if errors.Is(err, store.ErrRoomsBusy) {
		return ErrRoomsBusy
	}
	return err
}

// now is the service's clock, to the microsecond: the precision the
// database keeps.
func (s *RoomService) now() time.Time { return s.Now().Truncate(time.Microsecond) }

// List returns the household's rooms, in order.
func (s *RoomService) List(ctx context.Context) ([]store.Room, error) {
	if _, ok := auth.From(ctx); !ok {
		return nil, errNotSignedIn
	}
	var rooms []store.Room
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		rooms, err = s.Rooms.List(ctx)
		return err
	})
	return rooms, err
}

// Create adds a room, last. It refuses a name that is not a room name
// (ErrRoomNameBlank, ErrRoomNameUnusable), a name another room has, ignoring
// case (ErrRoomNameTaken), and a household that has MaxRooms already
// (ErrTooManyRooms).
func (s *RoomService) Create(ctx context.Context, name string) (store.Room, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.Room{}, errNotSignedIn
	}
	if err := s.allow(id.MemberID); err != nil {
		return store.Room{}, err
	}
	name, key, err := cleanRoomName(name)
	if err != nil {
		return store.Room{}, err
	}
	roomID, err := uuid.NewV7()
	if err != nil {
		return store.Room{}, fmt.Errorf("room id: %w", err)
	}
	now := s.now()
	var room store.Room
	var count int
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		// The count and the insert must not be separated by another
		// member's insert: the household's lock holds them together.
		if err := s.lock(ctx); err != nil {
			return err
		}
		current, err := s.Rooms.List(ctx)
		if err != nil {
			return err
		}
		if len(current) >= MaxRooms {
			return ErrTooManyRooms
		}
		room, err = s.Rooms.Create(ctx, store.NewRoom{ID: roomID, Name: name, NameKey: key, CreatedAt: now})
		if errors.Is(err, store.ErrRoomNameTaken) {
			return ErrRoomNameTaken
		}
		if err != nil {
			return err
		}
		count = len(current) + 1
		return nil
	})
	if err != nil {
		return store.Room{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "room added",
		slog.String(observability.KeyRoomID, room.ID.String()), slog.Int(observability.KeyCount, count))
	s.publish(ctx, id)
	return room, nil
}

// Rename changes a room's name, under the rules of Create's names. A room
// may take its own name in another case. A room that is not the household's
// is ErrRoomNotFound.
func (s *RoomService) Rename(ctx context.Context, roomID uuid.UUID, name string) (store.Room, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return store.Room{}, errNotSignedIn
	}
	if err := s.allow(id.MemberID); err != nil {
		return store.Room{}, err
	}
	name, key, err := cleanRoomName(name)
	if err != nil {
		return store.Room{}, err
	}
	now := s.now()
	var room store.Room
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		room, err = s.Rooms.Rename(ctx, roomID, name, key, now)
		switch {
		case errors.Is(err, store.ErrNotFound):
			return ErrRoomNotFound
		case errors.Is(err, store.ErrRoomNameTaken):
			return ErrRoomNameTaken
		}
		return err
	})
	if err != nil {
		return store.Room{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "room renamed",
		slog.String(observability.KeyRoomID, room.ID.String()))
	s.publish(ctx, id)
	return room, nil
}

// Delete removes a room. A room that is not the household's is
// ErrRoomNotFound.
func (s *RoomService) Delete(ctx context.Context, roomID uuid.UUID) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	if err := s.allow(id.MemberID); err != nil {
		return err
	}
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		if err := s.lock(ctx); err != nil {
			return err
		}
		if err := s.Rooms.Delete(ctx, roomID); errors.Is(err, store.ErrNotFound) {
			return ErrRoomNotFound
		} else if err != nil {
			return err
		}
		return nil
	})
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "room removed",
		slog.String(observability.KeyRoomID, roomID.String()))
	s.publish(ctx, id)
	return nil
}

// Reorder puts the household's rooms in the order given, which must hold
// every room of the household once each; otherwise nothing changes and the
// answer is ErrRoomsChanged (a room was added or removed since the caller
// read the list).
func (s *RoomService) Reorder(ctx context.Context, order []uuid.UUID) ([]store.Room, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return nil, errNotSignedIn
	}
	if err := s.allow(id.MemberID); err != nil {
		return nil, err
	}
	now := s.now()
	var rooms []store.Room
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		if err := s.lock(ctx); err != nil {
			return err
		}
		current, err := s.Rooms.List(ctx)
		if err != nil {
			return err
		}
		if !sameRooms(current, order) {
			return ErrRoomsChanged
		}
		if err := s.Rooms.Reorder(ctx, order, now); err != nil {
			return err
		}
		rooms, err = s.Rooms.List(ctx)
		return err
	})
	if err != nil {
		return nil, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "rooms reordered",
		slog.Int(observability.KeyCount, len(rooms)))
	s.publish(ctx, id)
	return rooms, nil
}

// publish tells every open screen of the household, the one that made the
// change included, that the rooms changed, after the change is committed. It
// carries no list: a screen reads the list again, so what it shows always
// follows the last commit, whatever order the messages arrive in.
func (s *RoomService) publish(ctx context.Context, id auth.Identity) {
	if s.Events != nil {
		s.Events.Publish(ctx, events.ToHousehold(id.HouseholdID), events.Message{Type: events.TypeRoomsChanged})
	}
}

// sameRooms reports whether order lists every room of current, once each.
func sameRooms(current []store.Room, order []uuid.UUID) bool {
	if len(current) != len(order) {
		return false
	}
	have := make(map[uuid.UUID]struct{}, len(current))
	for _, r := range current {
		have[r.ID] = struct{}{}
	}
	for _, id := range order {
		if _, ok := have[id]; !ok {
			return false
		}
		delete(have, id) // a second mention of the same room is not in the set any more
	}
	return len(have) == 0
}

// unifySpaces turns every Unicode space separator (category Zs: no-break,
// thin, ideographic space and the like) into an ordinary space, collapses
// each run of spaces into one, and trims the ends, so that names that only
// differ by how their spaces are written are the same name. Tabs and other
// controls are left alone: they are refused later.
func unifySpaces(s string) string {
	var b strings.Builder
	space := false
	for _, r := range s {
		if unicode.Is(unicode.Zs, r) {
			space = true
			continue
		}
		if space && b.Len() > 0 {
			b.WriteByte(' ')
		}
		space = false
		b.WriteRune(r)
	}
	return strings.TrimSpace(b.String())
}

// cleanRoomName returns a room name ready to store, and its key. The name
// is normalised (Unicode NFC), every space separator becomes one ordinary
// space (runs collapse) and the ends are trimmed, then must be 1 to 40 characters
// with at least one visible one, and hold no control character, line or
// paragraph separator, or invisible character (see unusableInRoomName; only
// the joiners emoji and some scripts need, and a variation selector right
// after a character, are allowed).
//
// The key is what the household's uniqueness rule compares, and does not
// depend on the database's locale. It is built in this order: the name is
// already NFC, so canonically equivalent spellings are the same string; every
// default-ignorable code point is removed, so that a joiner or selector
// hidden in a name cannot make it differ from the name without it; the rest
// is case folded (Unicode full case folding); and the result is normalised to
// NFC again, because folding and the removals can leave text that is not.
// "Écurie", "ÉCURIE" and a name typed with a combining accent are one name,
// and so are "Kitchen" and "Kit" + ZWNJ + "chen". Anything that computes the
// key again must follow the same order.
func cleanRoomName(name string) (clean, key string, err error) {
	name = unifySpaces(norm.NFC.String(name))
	n := utf8.RuneCountInString(name)
	switch {
	case n == 0:
		return "", "", ErrRoomNameBlank
	case n > maxRoomNameChars:
		return "", "", ErrRoomNameTooLong
	case strings.ContainsFunc(name, unusableInRoomName), misplacedSelector(name):
		return "", "", ErrRoomNameUnusable
	case !strings.ContainsFunc(name, visibleInName):
		return "", "", ErrRoomNameBlank
	}
	// A new caser each time: a cases.Caser keeps state and is not safe to share.
	key = norm.NFC.String(cases.Fold().String(stripIgnorable(name)))
	if key == "" { // cannot happen with a visible character; the index must never see it
		return "", "", ErrRoomNameBlank
	}
	return name, key, nil
}

// misplacedSelector reports whether name has a variation selector that is
// not U+FE0E or U+FE0F placed directly after a character that is visible
// itself (so not at the start, not after another selector or a joiner). With
// at most one per character the selectors cannot carry hidden text.
func misplacedSelector(name string) bool {
	prev := rune(-1)
	for _, r := range name {
		if isVariationSelector(r) && (!isEmojiSelector(r) || prev < 0 || !visibleInName(prev)) {
			return true
		}
		prev = r
	}
	return false
}

// unusableInRoomName is stricter than a member's name: names of rooms are
// also read by agents, so text people cannot see must not hide in them, and
// two rooms must not look the same while being different. Not allowed: what
// a member's name refuses, every formatting character (soft hyphen,
// zero-width space, word joiner, tag characters...), every other
// default-ignorable code point (Hangul fillers, the combining grapheme
// joiner, Khmer inherent vowels, Mongolian and other variation selectors),
// the blank Braille pattern, and the line and paragraph separators. Two
// exceptions: the zero-width joiner and non-joiner (emoji sequences,
// Persian), and U+FE0E and U+FE0F, whose place misplacedSelector checks.
func unusableInRoomName(r rune) bool {
	switch r {
	case '\u200C', '\u200D', '\uFE0E', '\uFE0F':
		return false
	}
	return unusableInName(r) || unicode.Is(unicode.Cf, r) || unicode.Is(unicode.Zl, r) || unicode.Is(unicode.Zp, r) ||
		isDefaultIgnorable(r) || r == '\u2800'
}
