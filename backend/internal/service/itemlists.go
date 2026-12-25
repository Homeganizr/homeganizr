package service

import (
	"context"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The two lists of the whole household's items (docs/places.md). Each costs
// one capped query and the places, whatever the household holds, so neither
// is limited per member, like the other plain reads.

const (
	// MaxListedItems is the most items one of the lists returns.
	MaxListedItems = 200
	// expiringSoonDays is how many days ahead an item expires soon.
	expiringSoonDays = 7
)

// LocatedItem is an item with where it is: Path goes from Home to the place it
// is in. Its notes are left out.
type LocatedItem struct {
	store.Item
	Path []store.Place
}

// Expiring returns the items whose expiry date is at most expiringSoonDays
// after the household's today, passed dates included, the nearest first and
// then by name, at most MaxListedItems, and whether there are more. today is
// the day the list was made for.
func (s *ItemService) Expiring(ctx context.Context) (today schedule.Date, items []LocatedItem, more bool, err error) {
	items, more, err = s.located(ctx, func(ctx context.Context) ([]store.Item, error) {
		household, err := s.Households.Get(ctx)
		if err != nil {
			return nil, err
		}
		if today, err = householdToday(household, s.Now()); err != nil {
			return nil, err
		}
		return s.Items.ListExpiring(ctx, today.AddDays(expiringSoonDays), MaxListedItems+1)
	})
	if err != nil {
		return schedule.Date{}, nil, false, err
	}
	return today, items, more, nil
}

// Low returns the items with a quantity below their minimum, by name, at most
// MaxListedItems, and whether there are more.
func (s *ItemService) Low(ctx context.Context) (items []LocatedItem, more bool, err error) {
	return s.located(ctx, func(ctx context.Context) ([]store.Item, error) {
		return s.Items.ListLow(ctx, MaxListedItems+1)
	})
}

// located gives the items list returns their paths. list is asked for one item
// more than a list shows, which says whether there are more.
func (s *ItemService) located(ctx context.Context, list func(ctx context.Context) ([]store.Item, error)) ([]LocatedItem, bool, error) {
	if _, ok := auth.From(ctx); !ok {
		return nil, false, errNotSignedIn
	}
	var items []store.Item
	var places []store.Place
	// One moment for both reads, so that each item's place is among the places.
	err := s.Tx.DoSnapshot(ctx, func(ctx context.Context) error {
		var err error
		if items, err = list(ctx); err != nil {
			return err
		}
		if err = s.addPictures(ctx, items); err != nil {
			return err
		}
		places, err = s.Places.List(ctx)
		return err
	})
	if err != nil {
		return nil, false, err
	}
	more := len(items) > MaxListedItems
	out, err := locate(items[:min(len(items), MaxListedItems)], places)
	return out, more, err
}

// OfTask returns the items the task names, by name. It reads in the caller's
// transaction (TaskItems).
func (s *ItemService) OfTask(ctx context.Context, task uuid.UUID) ([]LocatedItem, error) {
	items, err := s.Items.ListOfTask(ctx, task)
	if err != nil || len(items) == 0 {
		return nil, err
	}
	if err := s.addPictures(ctx, items); err != nil {
		return nil, err
	}
	places, err := s.Places.List(ctx)
	if err != nil {
		return nil, err
	}
	return locate(items, places)
}

// locate gives each item its path among the places.
func locate(items []store.Item, places []store.Place) ([]LocatedItem, error) {
	tree, err := newPlaceTree(places)
	if err != nil {
		return nil, err
	}
	out := make([]LocatedItem, len(items))
	for i, item := range items {
		out[i] = LocatedItem{Item: item, Path: tree.path(item.PlaceID)}
		if out[i].Path == nil {
			return nil, errListedPathIsNotATree
		}
	}
	return out, nil
}
