package service

import (
	"cmp"
	"context"
	"errors"
	"slices"
	"sync"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The search reads the names of all the household's items and places and
// compares them here, not in PostgreSQL. What is typed never reaches the
// database, so no search text can make a query slow, and what one search can
// cost is known: 22000 names at most, each compared in a bounded number of
// steps (see namematch.go).

const (
	// MaxSearchResults is the most results a search returns.
	MaxSearchResults = 50
	// SearchRatePerMinute searches a minute for a member, after SearchBurst
	// at once: a person who types, with the web's pause between requests,
	// does not meet it.
	SearchRatePerMinute = 120
	SearchBurst         = 30
	// searchesAtOnce is how many searches one process makes at the same time,
	// for all households. Each uses up to one processor and some tens of megabytes,
	// and for part of it one of the pool's connections.
	searchesAtOnce = 3
	// searchesWaiting is how many searches of one household wait for their
	// turn; one more is refused at once.
	searchesWaiting = 10
	// searchWait is how long a search waits for its turn.
	searchWait = 2 * time.Second
	// namesBetweenChecks is how many names are compared between two looks at
	// whether the request was given up.
	namesBetweenChecks = 256
)

// ErrSearchBusy: too many searches are being made at once.
var ErrSearchBusy = errors.New("other searches are being made: try again")

// FoundKind is what a search result is.
type FoundKind int

const (
	FoundItem FoundKind = iota
	FoundPlace
)

// Found is an item or a place a search found.
type Found struct {
	Kind FoundKind
	ID   uuid.UUID
	Name string
	// Path is the places from Home down to the place the item is in, or to
	// the found place itself.
	Path []store.Place
	// Picture is nil when it has none.
	Picture *store.Picture
}

// SearchGate bounds the searches made at once: one for each household, so
// that a household with many members and access tokens cannot take every
// turn, and searchesAtOnce for the process.
type SearchGate struct {
	turns      chan struct{}
	wait       time.Duration
	mu         sync.Mutex
	households map[uuid.UUID]*householdGate
}

// householdGate is one household's turn, kept while a search holds it or
// waits for it.
type householdGate struct {
	turn  chan struct{}
	users int
}

func NewSearchGate() *SearchGate {
	return &SearchGate{turns: make(chan struct{}, searchesAtOnce), wait: searchWait, households: map[uuid.UUID]*householdGate{}}
}

// enter waits for the household's turn, then for one of the process's. The
// caller calls leave when its search is over. It returns ErrSearchBusy when
// the wait is too long, or ctx's error.
func (g *SearchGate) enter(ctx context.Context, household uuid.UUID) (leave func(), err error) {
	g.mu.Lock()
	h, ok := g.households[household]
	if !ok {
		h = &householdGate{turn: make(chan struct{}, 1)}
		g.households[household] = h
	}
	if h.users > searchesWaiting {
		g.mu.Unlock()
		return nil, ErrSearchBusy
	}
	h.users++
	g.mu.Unlock()
	forget := func() {
		g.mu.Lock()
		defer g.mu.Unlock()
		if h.users--; h.users == 0 {
			delete(g.households, household)
		}
	}
	timer := time.NewTimer(g.wait)
	defer timer.Stop()
	take := func(turn chan struct{}) error {
		select {
		case turn <- struct{}{}:
			return nil
		case <-timer.C:
			return ErrSearchBusy
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	if err := take(h.turn); err != nil {
		forget()
		return nil, err
	}
	if err := take(g.turns); err != nil {
		<-h.turn
		forget()
		return nil, err
	}
	return func() {
		<-g.turns
		<-h.turn
		forget()
	}, nil
}

// Search returns the household's items and places whose name holds every word
// of text, the closest first, at most MaxSearchResults, and whether there
// were more. Case and accents do not count, and a word may hold one mistake
// (see finder). A text with no letter or digit finds nothing.
func (s *ItemService) Search(ctx context.Context, text string) (found []Found, more bool, err error) {
	id, ok := auth.From(ctx)
	if !ok {
		return nil, false, errNotSignedIn
	}
	if err := allowed(s.SearchLimiter, id.MemberID, LimitSearch); err != nil {
		return nil, false, err
	}
	leave, err := s.SearchGate.enter(ctx, id.HouseholdID)
	if err != nil {
		return nil, false, err
	}
	defer leave()

	var places []store.Place
	var items []store.ItemName
	// One moment for both reads, so that each item's place is among the
	// places. No lock is taken, and the connection is given back before the
	// names are compared.
	err = s.Tx.DoSnapshot(ctx, func(ctx context.Context) error {
		var err error
		if places, err = s.Places.List(ctx); err != nil {
			return err
		}
		items, err = s.Items.Names(ctx)
		return err
	})
	if err != nil {
		return nil, false, err
	}
	tree, err := newPlaceTree(places)
	if err != nil {
		return nil, false, err
	}

	closest := closestNames{finder: newFinder(text)}
	if len(closest.finder.want) == 0 {
		return nil, false, nil
	}
	for i := range len(places) + len(items) {
		if i%namesBetweenChecks == 0 && ctx.Err() != nil {
			return nil, false, ctx.Err()
		}
		if i < len(places) {
			closest.look(Found{Kind: FoundPlace, ID: places[i].ID, Name: places[i].Name}, places[i].ID)
		} else {
			item := items[i-len(places)]
			closest.look(Found{Kind: FoundItem, ID: item.ID, Name: item.Name}, item.PlaceID)
		}
	}
	found = make([]Found, len(closest.best))
	for i, c := range closest.best {
		found[i] = c.Found
		if found[i].Path = tree.path(c.place); found[i].Path == nil {
			return nil, false, errListedPathIsNotATree
		}
	}
	if err := s.addFoundPictures(ctx, found); err != nil {
		return nil, false, err
	}
	return found, closest.more, nil
}

// addFoundPictures gives the results the picture each has. Only what was found
// is asked for, after the names were compared: a picture is as it is then.
func (s *ItemService) addFoundPictures(ctx context.Context, found []Found) error {
	var items []uuid.UUID
	for _, f := range found {
		if f.Kind == FoundItem {
			items = append(items, f.ID)
		}
	}
	if s.Pictures == nil || len(found) == 0 {
		return nil
	}
	return s.Tx.Do(ctx, func(ctx context.Context) error {
		of := map[FoundKind]map[uuid.UUID]store.Picture{}
		var err error
		if len(items) > 0 {
			if of[FoundItem], err = s.Pictures.OfItems(ctx, items); err != nil {
				return err
			}
		}
		if len(items) < len(found) {
			if of[FoundPlace], err = s.Pictures.OfPlaces(ctx); err != nil {
				return err
			}
		}
		for i, f := range found {
			if picture, ok := of[f.Kind][f.ID]; ok {
				found[i].Picture = &picture
			}
		}
		return nil
	})
}

// path is the places from Home down to the place; nil when it is not in the
// tree.
func (t placeTree) path(id uuid.UUID) []store.Place {
	var out []store.Place
	for {
		p, ok := t.byID[id]
		if !ok || len(out) == store.MaxPlaceDepth {
			return nil
		}
		out = append(out, p)
		if p.ParentID == nil {
			slices.Reverse(out)
			return out
		}
		id = *p.ParentID
	}
}

// closestNames keeps the MaxSearchResults closest names a finder has seen,
// in order, and nothing of the others.
type closestNames struct {
	finder *finder
	best   []closeName
	more   bool
}

type closeName struct {
	Found
	place    uuid.UUID // where Path ends
	distance int
	folded   []rune
}

// before is the order of the results: the distance, the name, then items
// before places.
func (a closeName) before(b closeName) int {
	return cmp.Or(cmp.Compare(a.distance, b.distance), slices.Compare(a.folded, b.folded), cmp.Compare(a.Kind, b.Kind),
		slices.Compare(a.ID[:], b.ID[:]))
}

func (c *closestNames) look(f Found, place uuid.UUID) {
	distance, ok := c.finder.match(f.Name)
	if !ok {
		return
	}
	n := closeName{Found: f, place: place, distance: distance, folded: c.finder.text}
	at, _ := slices.BinarySearchFunc(c.best, n, closeName.before)
	if len(c.best) == MaxSearchResults {
		c.more = true
		if at == MaxSearchResults {
			return
		}
		c.best = c.best[:MaxSearchResults-1]
	}
	n.folded = slices.Clone(n.folded) // the finder writes over its own
	c.best = slices.Insert(c.best, at, n)
}
