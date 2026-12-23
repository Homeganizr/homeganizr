package service

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// namesOnly answers the search's two reads and says when they are over.
type namesOnly struct {
	SnapshotTransactor
	store.ItemRepository
	names []store.ItemName
	read  func()
}

func (n namesOnly) DoSnapshot(ctx context.Context, fn func(context.Context) error) error {
	defer n.read()
	return fn(ctx)
}

func (n namesOnly) Names(context.Context) ([]store.ItemName, error) { return n.names, nil }

type homeOnly struct {
	store.PlaceRepository
	home store.Place
}

func (h homeOnly) List(context.Context) ([]store.Place, error) { return []store.Place{h.home}, nil }

// A search whose request is given up stops between two names, and gives its
// turn back.
func TestAGivenUpSearchStops(t *testing.T) {
	home := store.Place{ID: uuid.New(), Name: "Home"}
	ctx, cancel := context.WithCancel(auth.With(t.Context(), auth.Identity{HouseholdID: uuid.New(), MemberID: uuid.New()}))
	defer cancel()
	storage := namesOnly{names: []store.ItemName{{ID: uuid.New(), PlaceID: home.ID, Name: "Drill"}}, read: func() {}}
	s := &ItemService{Items: storage, Places: homeOnly{home: home}, Tx: storage, SearchGate: NewSearchGate()}
	found, _, err := s.Search(ctx, "drill")
	require.NoError(t, err)
	require.Len(t, found, 1)

	storage.read = cancel
	s.Tx = storage
	_, _, err = s.Search(ctx, "drill")
	require.ErrorIs(t, err, context.Canceled)
	assert.Empty(t, s.SearchGate.households)
	assert.Empty(t, s.SearchGate.turns)
}

// One household never holds more than one of the process's turns, a wait has
// an end, and nothing is left behind.
func TestSearchGate(t *testing.T) {
	g := NewSearchGate()
	g.wait = 50 * time.Millisecond
	ctx := t.Context()
	busy := uuid.New()
	leave, err := g.enter(ctx, busy)
	require.NoError(t, err)
	_, err = g.enter(ctx, busy)
	require.ErrorIs(t, err, ErrSearchBusy, "one search at a time in a household")

	leaves := []func(){leave}
	for range searchesAtOnce - 1 {
		leave, err := g.enter(ctx, uuid.New())
		require.NoError(t, err, "another household is not held up")
		leaves = append(leaves, leave)
	}
	_, err = g.enter(ctx, uuid.New())
	require.ErrorIs(t, err, ErrSearchBusy, "the process's turns are taken")
	given, cancel := context.WithCancel(ctx)
	cancel()
	_, err = g.enter(given, uuid.New())
	require.ErrorIs(t, err, context.Canceled)

	// Beyond the queue of a household, no wait at all.
	g.wait = time.Minute
	waited := make(chan func(), searchesWaiting)
	for range searchesWaiting {
		go func() {
			leave, err := g.enter(ctx, busy)
			if assert.NoError(t, err) {
				waited <- leave
			}
		}()
	}
	require.Eventually(t, func() bool {
		g.mu.Lock()
		defer g.mu.Unlock()
		return g.households[busy].users == 1+searchesWaiting
	}, 10*time.Second, time.Millisecond)
	_, err = g.enter(ctx, busy)
	require.ErrorIs(t, err, ErrSearchBusy)

	for _, leave := range leaves {
		leave()
	}
	for range searchesWaiting {
		(<-waited)()
	}
	assert.Empty(t, g.households)
	assert.Empty(t, g.turns)
}
