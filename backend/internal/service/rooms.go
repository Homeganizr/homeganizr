package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a request about rooms is refused. The handler turns each into its
// answer; none of them is a failure of the server.
var (
	ErrRoomNameBlank    = errors.New("the room name is empty once trimmed, shows no visible character, or is longer than 40 characters")
	ErrRoomNameUnusable = errors.New("the room name holds control characters")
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
	// Events delivers the new list to the household's open screens. Nil
	// publishes nothing.
	Events events.Publisher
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
	name, err := cleanRoomName(name)
	if err != nil {
		return store.Room{}, err
	}
	roomID, err := uuid.NewV7()
	if err != nil {
		return store.Room{}, fmt.Errorf("room id: %w", err)
	}
	now := s.now()
	var room store.Room
	var rooms []store.Room
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		// The count and the insert must not be separated by another
		// member's insert: the household's lock holds them together.
		if err := s.Rooms.Lock(ctx); err != nil {
			return err
		}
		current, err := s.Rooms.List(ctx)
		if err != nil {
			return err
		}
		if len(current) >= MaxRooms {
			return ErrTooManyRooms
		}
		room, err = s.Rooms.Create(ctx, store.NewRoom{ID: roomID, Name: name, CreatedAt: now})
		if errors.Is(err, store.ErrRoomNameTaken) {
			return ErrRoomNameTaken
		}
		if err != nil {
			return err
		}
		rooms = append(current, room)
		return nil
	})
	if err != nil {
		return store.Room{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "room added",
		slog.String(observability.KeyRoomID, room.ID.String()), slog.Int(observability.KeyCount, len(rooms)))
	s.publish(ctx, id, rooms)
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
	name, err := cleanRoomName(name)
	if err != nil {
		return store.Room{}, err
	}
	now := s.now()
	var room store.Room
	var rooms []store.Room
	err = s.Tx.Do(ctx, func(ctx context.Context) error {
		var err error
		room, err = s.Rooms.Rename(ctx, roomID, name, now)
		switch {
		case errors.Is(err, store.ErrNotFound):
			return ErrRoomNotFound
		case errors.Is(err, store.ErrRoomNameTaken):
			return ErrRoomNameTaken
		case err != nil:
			return err
		}
		rooms, err = s.Rooms.List(ctx)
		return err
	})
	if err != nil {
		return store.Room{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "room renamed",
		slog.String(observability.KeyRoomID, room.ID.String()), slog.Int(observability.KeyCount, len(rooms)))
	s.publish(ctx, id, rooms)
	return room, nil
}

// Delete removes a room. A room that is not the household's is
// ErrRoomNotFound.
func (s *RoomService) Delete(ctx context.Context, roomID uuid.UUID) error {
	id, ok := auth.From(ctx)
	if !ok {
		return errNotSignedIn
	}
	var rooms []store.Room
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		if err := s.Rooms.Lock(ctx); err != nil {
			return err
		}
		if err := s.Rooms.Delete(ctx, roomID); errors.Is(err, store.ErrNotFound) {
			return ErrRoomNotFound
		} else if err != nil {
			return err
		}
		var err error
		rooms, err = s.Rooms.List(ctx)
		return err
	})
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "room removed",
		slog.String(observability.KeyRoomID, roomID.String()), slog.Int(observability.KeyCount, len(rooms)))
	s.publish(ctx, id, rooms)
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
	now := s.now()
	var rooms []store.Room
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		if err := s.Rooms.Lock(ctx); err != nil {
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
	s.publish(ctx, id, rooms)
	return rooms, nil
}

// publish hands the complete list to every open screen of the household,
// the one that made the change included.
func (s *RoomService) publish(ctx context.Context, id auth.Identity, rooms []store.Room) {
	if s.Events != nil {
		s.Events.Publish(ctx, events.ToHousehold(id.HouseholdID), events.Message{Type: events.TypeRoomsChanged, Payload: rooms})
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

// cleanRoomName trims a room name and checks it: 1 to 40 characters, one at
// least visible, none a control character.
func cleanRoomName(name string) (string, error) {
	name = strings.TrimSpace(name)
	if n := utf8.RuneCountInString(name); n < 1 || n > maxRoomNameChars {
		return "", ErrRoomNameBlank
	}
	if strings.ContainsFunc(name, unusableInName) {
		return "", ErrRoomNameUnusable
	}
	if !strings.ContainsFunc(name, visibleInName) {
		return "", ErrRoomNameBlank
	}
	return name, nil
}
