package service_test

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// memRooms is a household's rooms held in memory, in order.
type memRooms struct {
	rooms  []store.Room
	locked int
}

func (m *memRooms) Lock(context.Context) error { m.locked++; return nil }

func (m *memRooms) List(context.Context) ([]store.Room, error) {
	return append([]store.Room(nil), m.rooms...), nil
}

func (m *memRooms) taken(name string, except uuid.UUID) bool {
	for _, r := range m.rooms {
		if r.ID != except && strings.EqualFold(r.Name, name) {
			return true
		}
	}
	return false
}

func (m *memRooms) Create(_ context.Context, n store.NewRoom) (store.Room, error) {
	if m.taken(n.Name, uuid.Nil) {
		return store.Room{}, store.ErrRoomNameTaken
	}
	r := store.Room{ID: n.ID, Name: n.Name, CreatedAt: n.CreatedAt, UpdatedAt: n.CreatedAt}
	m.rooms = append(m.rooms, r)
	return r, nil
}

func (m *memRooms) Rename(_ context.Context, id uuid.UUID, name string, at time.Time) (store.Room, error) {
	for i, r := range m.rooms {
		if r.ID != id {
			continue
		}
		if m.taken(name, id) {
			return store.Room{}, store.ErrRoomNameTaken
		}
		m.rooms[i].Name, m.rooms[i].UpdatedAt = name, at
		return m.rooms[i], nil
	}
	return store.Room{}, store.ErrNotFound
}

func (m *memRooms) Delete(_ context.Context, id uuid.UUID) error {
	for i, r := range m.rooms {
		if r.ID == id {
			m.rooms = append(m.rooms[:i], m.rooms[i+1:]...)
			return nil
		}
	}
	return store.ErrNotFound
}

func (m *memRooms) Reorder(_ context.Context, ids []uuid.UUID, _ time.Time) error {
	byID := map[uuid.UUID]store.Room{}
	for _, r := range m.rooms {
		byID[r.ID] = r
	}
	m.rooms = m.rooms[:0:0]
	for _, id := range ids {
		m.rooms = append(m.rooms, byID[id])
	}
	return nil
}

// directTx runs fn at once.
type directTx struct{}

func (directTx) Do(ctx context.Context, fn func(context.Context) error) error { return fn(ctx) }

// recorded is a publisher that keeps what it was given.
type recorded struct {
	to   []events.Audience
	msgs []events.Message
}

func (r *recorded) Publish(_ context.Context, to events.Audience, msg events.Message) {
	r.to = append(r.to, to)
	r.msgs = append(r.msgs, msg)
}

type roomsFixture struct {
	svc       *service.RoomService
	repo      *memRooms
	pub       *recorded
	logs      *logtest.Recorder
	household uuid.UUID
}

func newRoomsFixture(t *testing.T) (roomsFixture, context.Context) {
	t.Helper()
	logger, logs := logtest.New(t)
	hh := uuid.New()
	ctx := auth.With(observability.WithLogger(t.Context(), logger), auth.Identity{MemberID: uuid.New(), HouseholdID: hh})
	repo, pub := &memRooms{}, &recorded{}
	return roomsFixture{
		svc:  &service.RoomService{Rooms: repo, Tx: directTx{}, Now: fixedClock, Events: pub},
		repo: repo, pub: pub, logs: logs, household: hh,
	}, ctx
}

func names(rooms []store.Room) []string {
	out := make([]string, len(rooms))
	for i, r := range rooms {
		out[i] = r.Name
	}
	return out
}

func TestRoomNameRules(t *testing.T) {
	long := strings.Repeat("é", 40)
	for name, tc := range map[string]struct {
		in   string
		want string // the stored name, or ""
		err  error
	}{
		"plain":                 {in: "Kitchen", want: "Kitchen"},
		"trimmed":               {in: "  Kitchen \t", want: "Kitchen"},
		"inner spaces kept":     {in: "Guest  room", want: "Guest  room"},
		"forty characters":      {in: long, want: long},
		"forty-one characters":  {in: long + "x", err: service.ErrRoomNameBlank},
		"empty":                 {in: "", err: service.ErrRoomNameBlank},
		"spaces only":           {in: "   ", err: service.ErrRoomNameBlank},
		"zero width only":       {in: "\u200b\u200b", err: service.ErrRoomNameBlank},
		"control character":     {in: "Kit\nchen", err: service.ErrRoomNameUnusable},
		"bidirectional control": {in: "Kit\u202echen", err: service.ErrRoomNameUnusable},
		"emoji with a joiner":   {in: "🛁‍🛁", want: "🛁‍🛁"},
	} {
		t.Run(name, func(t *testing.T) {
			f, ctx := newRoomsFixture(t)
			room, err := f.svc.Create(ctx, tc.in)
			if tc.err != nil {
				assert.ErrorIs(t, err, tc.err)
				assert.Empty(t, f.repo.rooms)
				assert.Empty(t, f.pub.msgs, "nothing is published for a refusal")
				// Renaming follows the same rules.
				seed, err := f.svc.Create(ctx, "Seed")
				require.NoError(t, err)
				_, err = f.svc.Rename(ctx, seed.ID, tc.in)
				assert.ErrorIs(t, err, tc.err)
				return
			}
			require.NoError(t, err)
			assert.Equal(t, tc.want, room.Name)
		})
	}
}

func TestCreateRoomsGoLastAndAreAnnounced(t *testing.T) {
	f, ctx := newRoomsFixture(t)
	for _, n := range []string{"Kitchen", "Hall", "Garage"} {
		_, err := f.svc.Create(ctx, n)
		require.NoError(t, err)
	}
	list, err := f.svc.List(ctx)
	require.NoError(t, err)
	assert.Equal(t, []string{"Kitchen", "Hall", "Garage"}, names(list))

	require.Len(t, f.pub.msgs, 3)
	assert.Equal(t, events.ToHousehold(f.household), f.pub.to[2], "the whole household hears of it")
	assert.Equal(t, events.TypeRoomsChanged, f.pub.msgs[2].Type)
	assert.Equal(t, list, f.pub.msgs[2].Payload, "with the complete ordered list")
	assert.Equal(t, 3, f.repo.locked, "each add holds the household's lock")
}

func TestCreateRefusesTheNameAnotherRoomHas(t *testing.T) {
	f, ctx := newRoomsFixture(t)
	_, err := f.svc.Create(ctx, "Kitchen")
	require.NoError(t, err)
	_, err = f.svc.Create(ctx, "  KITCHEN ")
	assert.ErrorIs(t, err, service.ErrRoomNameTaken)
	assert.Len(t, f.pub.msgs, 1)
}

func TestTheHouseholdHoldsAtMostOneHundredRooms(t *testing.T) {
	f, ctx := newRoomsFixture(t)
	for i := range service.MaxRooms {
		_, err := f.svc.Create(ctx, "Room "+strings.Repeat("x", i%5)+string(rune('A'+i/5)))
		require.NoError(t, err, i)
	}
	_, err := f.svc.Create(ctx, "One too many")
	assert.ErrorIs(t, err, service.ErrTooManyRooms)
	assert.Len(t, f.repo.rooms, service.MaxRooms)
	assert.Len(t, f.pub.msgs, service.MaxRooms, "the refusal publishes nothing")

	// Removing one makes room for one.
	require.NoError(t, f.svc.Delete(ctx, f.repo.rooms[0].ID))
	_, err = f.svc.Create(ctx, "One too many")
	require.NoError(t, err)
}

func TestRenameAllowsTheRoomsOwnNameInAnotherCase(t *testing.T) {
	f, ctx := newRoomsFixture(t)
	k, err := f.svc.Create(ctx, "kitchen")
	require.NoError(t, err)
	h, err := f.svc.Create(ctx, "Hall")
	require.NoError(t, err)

	got, err := f.svc.Rename(ctx, k.ID, "Kitchen")
	require.NoError(t, err)
	assert.Equal(t, "Kitchen", got.Name)
	assert.Equal(t, k.ID, got.ID)
	_, err = f.svc.Rename(ctx, h.ID, "KITCHEN")
	assert.ErrorIs(t, err, service.ErrRoomNameTaken)
	_, err = f.svc.Rename(ctx, uuid.New(), "Elsewhere")
	assert.ErrorIs(t, err, service.ErrRoomNotFound)

	last := f.pub.msgs[len(f.pub.msgs)-1]
	assert.Equal(t, []string{"Kitchen", "Hall"}, names(last.Payload.([]store.Room)))
}

func TestDeleteRemovesTheRoomAndAnnouncesTheRest(t *testing.T) {
	f, ctx := newRoomsFixture(t)
	k, _ := f.svc.Create(ctx, "Kitchen")
	_, _ = f.svc.Create(ctx, "Hall")
	require.NoError(t, f.svc.Delete(ctx, k.ID))
	assert.ErrorIs(t, f.svc.Delete(ctx, k.ID), service.ErrRoomNotFound, "a second time it is gone")
	last := f.pub.msgs[len(f.pub.msgs)-1]
	assert.Equal(t, []string{"Hall"}, names(last.Payload.([]store.Room)))
	assert.Len(t, f.pub.msgs, 3, "the refused delete announced nothing")
}

func TestReorderNeedsExactlyTheCurrentRooms(t *testing.T) {
	f, ctx := newRoomsFixture(t)
	var ids []uuid.UUID
	for _, n := range []string{"Kitchen", "Hall", "Garage"} {
		r, err := f.svc.Create(ctx, n)
		require.NoError(t, err)
		ids = append(ids, r.ID)
	}
	k, h, g := ids[0], ids[1], ids[2]
	before := len(f.pub.msgs)

	for name, order := range map[string][]uuid.UUID{
		"one missing":                   {g, k},
		"none":                          {},
		"an extra room":                 {g, h, k, uuid.New()},
		"a stranger":                    {g, h, uuid.New()},
		"a duplicate":                   {g, g, k},
		"a duplicate and a missing one": {g, k, k},
	} {
		_, err := f.svc.Reorder(ctx, order)
		assert.ErrorIs(t, err, service.ErrRoomsChanged, name)
	}
	list, _ := f.svc.List(ctx)
	assert.Equal(t, []string{"Kitchen", "Hall", "Garage"}, names(list), "a refused reorder changes nothing")
	assert.Len(t, f.pub.msgs, before, "and announces nothing")

	got, err := f.svc.Reorder(ctx, []uuid.UUID{g, k, h})
	require.NoError(t, err)
	assert.Equal(t, []string{"Garage", "Kitchen", "Hall"}, names(got))
	assert.Equal(t, got, f.pub.msgs[len(f.pub.msgs)-1].Payload)
}

func TestReorderOfNoRoomsIsAllowed(t *testing.T) {
	f, ctx := newRoomsFixture(t)
	got, err := f.svc.Reorder(ctx, nil)
	require.NoError(t, err)
	assert.Empty(t, got)
}

func TestRoomsNeedASignedInMember(t *testing.T) {
	f, _ := newRoomsFixture(t)
	ctx := t.Context()
	_, err := f.svc.List(ctx)
	assert.Error(t, err)
	_, err = f.svc.Create(ctx, "Kitchen")
	assert.Error(t, err)
	_, err = f.svc.Rename(ctx, uuid.New(), "Kitchen")
	assert.Error(t, err)
	assert.Error(t, f.svc.Delete(ctx, uuid.New()))
	_, err = f.svc.Reorder(ctx, nil)
	assert.Error(t, err)
	assert.Empty(t, f.repo.rooms)
}

func TestRoomChangesAreLoggedWithIdsOnly(t *testing.T) {
	f, ctx := newRoomsFixture(t)
	const secret = "Secret Lair"
	k, err := f.svc.Create(ctx, secret)
	require.NoError(t, err)
	_, err = f.svc.Rename(ctx, k.ID, secret+" 2")
	require.NoError(t, err)
	_, err = f.svc.Reorder(ctx, []uuid.UUID{k.ID})
	require.NoError(t, err)
	require.NoError(t, f.svc.Delete(ctx, k.ID))

	for _, msg := range []string{"room added", "room renamed", "rooms reordered", "room removed"} {
		line := f.logs.One(msg)
		assert.Equal(t, "INFO", line.Level, msg)
	}
	assert.Equal(t, k.ID.String(), f.logs.One("room added").Str(observability.KeyRoomID))
	assert.NotContains(t, f.logs.Text(), "Secret")
}

func TestAnAbsentPublisherIsFine(t *testing.T) {
	f, ctx := newRoomsFixture(t)
	f.svc.Events = nil
	_, err := f.svc.Create(ctx, "Kitchen")
	require.NoError(t, err)
}
