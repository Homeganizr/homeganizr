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
	Transactor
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
	ctx, cancel := context.WithCancel(auth.With(t.Context(), auth.Identity{MemberID: uuid.New()}))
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
	assert.Empty(t, s.SearchGate.places)
	assert.Empty(t, s.SearchGate.turn)
}

// One search is made at a time, few wait, a wait has an end, and nothing is
// left behind.
func TestSearchGate(t *testing.T) {
	g := NewSearchGate()
	g.wait = 50 * time.Millisecond
	ctx := t.Context()
	leave, err := g.enter(ctx)
	require.NoError(t, err)
	_, err = g.enter(ctx)
	require.ErrorIs(t, err, ErrSearchBusy, "one at a time")
	given, cancel := context.WithCancel(ctx)
	cancel()
	_, err = g.enter(given)
	require.ErrorIs(t, err, context.Canceled)

	// Beyond those that may wait, no wait at all.
	g.wait = time.Minute
	waited := make(chan func(), searchesWaiting)
	for range searchesWaiting {
		go func() {
			leave, err := g.enter(ctx)
			if assert.NoError(t, err) {
				waited <- leave
			}
		}()
	}
	require.Eventually(t, func() bool { return len(g.places) == 1+searchesWaiting }, 10*time.Second, time.Millisecond)
	_, err = g.enter(ctx)
	require.ErrorIs(t, err, ErrSearchBusy)

	leave()
	for range searchesWaiting {
		(<-waited)()
	}
	assert.Empty(t, g.places)
	assert.Empty(t, g.turn)
}
