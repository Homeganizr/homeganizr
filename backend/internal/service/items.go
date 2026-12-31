package service

import (
	"bytes"
	"cmp"
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Why a request about items is refused. The handler turns each into its
// answer; none of them is a failure of the server.
var (
	ErrItemNameBlank        = errors.New("the item name is empty once trimmed, or shows no visible character")
	ErrItemNameTooLong      = errors.New("the item name is longer than 120 characters")
	ErrItemNameUnusable     = errors.New("the item name holds control, separator or invisible formatting characters")
	ErrItemNotesTooLong     = errors.New("the item notes are longer than 2000 characters")
	ErrItemNotesUnusable    = errors.New("the item notes hold characters that cannot be used")
	ErrItemExpiry           = errors.New("the item expiry date is outside the years accepted")
	ErrItemCursor           = errors.New("the cursor does not have the form of one")
	ErrItemNotFound         = errors.New("there is no such item in the household")
	ErrItemPlaceNotFound    = errors.New("the item's place is not a place of the household")
	ErrTooManyItems         = errors.New("the household already has the most items it can have")
	ErrNoQuantity           = errors.New("the item has no quantity to count from")
	ErrQuantityOutOfRange   = errors.New("the quantity would be below 0 or above 9999")
	ErrNoQuantityChange     = errors.New("the change of quantity is zero")
	ErrItemsBusy            = errors.New("the household's places and items are being changed by other requests: try again")
	errListedPathIsNotATree = errors.New("a place or an item has no path to Home")
)

const (
	// MaxItems is the most items a household can have.
	MaxItems = 20000
	// MaxItemsPage is the most items of a place one request returns.
	MaxItemsPage = 200
	// maxItemNameKey is the most characters of a name that order a list; the
	// table holds the same limit.
	maxItemNameKey = 120
	// maxItemNameChars is the longest item name, in characters.
	maxItemNameChars = 120
	// minExpiryYear keeps out the dates a half-typed year gives.
	minExpiryYear = 1900
)

// ItemService lists, reads, adds, edits, counts, moves and deletes the items
// of the signed-in member's household, lists those that expire soon or run
// low, and searches its items and places. Any
// member may do any of it.
type ItemService struct {
	Items  store.ItemRepository
	Places store.PlaceRepository
	// Pictures says which items have a picture. Nil shows none.
	Pictures store.PictureRepository
	Members  MemberHold
	// Tasks finds the tasks that name an item (TaskService).
	Tasks ItemTasks
	// Households says the household's time zone, which decides "today".
	Households store.HouseholdRepository
	Tx         Transactor
	Now        func() time.Time
	// Events tells the household's open screens that the items changed. Nil
	// publishes nothing.
	Events events.Publisher
	// Limiter limits the changes of one member: the PlaceService's own, since
	// changes to places and items count together. Nil limits nothing.
	Limiter *MemberLimiter
	// SearchLimiter limits the searches of one member. Nil limits nothing.
	SearchLimiter *MemberLimiter
	// SearchGate bounds the searches made at once.
	SearchGate *SearchGate
}

// NewItem is an item to add. The zero ExpiresOn is no expiry date.
type NewItem struct {
	PlaceID           uuid.UUID
	Name, Notes       string
	Quantity, Minimum *int
	ExpiresOn         schedule.Date
}

// ItemEdit is what to change of an item: a nil field keeps the stored value,
// and the flags remove one.
type ItemEdit struct {
	Name, Notes                     *string
	Quantity, Minimum               *int
	ExpiresOn                       *schedule.Date
	NoQuantity, NoMinimum, NoExpiry bool
}

// List returns one page of the items directly in the place, by name without
// regard to case and accents, without their notes: at most limit of them (1 to
// MaxItemsPage), those after cursor, which is "" for the first page or the
// next of the page before. next is "" on the last page. A place that is not
// the household's is ErrPlaceNotFound, a cursor that does not have the form of
// one ErrItemCursor.
func (s *ItemService) List(ctx context.Context, place uuid.UUID, cursor string, limit int) (items []store.Item, next string, err error) {
	if _, ok := auth.From(ctx); !ok {
		return nil, "", errNotSignedIn
	}
	from, err := readItemCursor(cursor)
	if err != nil {
		return nil, "", err
	}
	limit = min(max(limit, 1), MaxItemsPage)
	err = s.Tx.DoSnapshot(ctx, func(ctx context.Context) error {
		after, err := s.resume(ctx, from)
		if err != nil {
			return err
		}
		items, err = s.Items.ListIn(ctx, place, after, limit+1)
		if err != nil {
			return err
		}
		if len(items) > 0 { // an item is always in a current place
			return s.addPictures(ctx, items)
		}
		places, err := s.Places.List(ctx)
		if err == nil && !slices.ContainsFunc(places, func(p store.Place) bool { return p.ID == place }) {
			return ErrPlaceNotFound
		}
		return err
	})
	if err != nil {
		return nil, "", err
	}
	if len(items) > limit {
		next = itemCursor{last: items[limit-1].ID, following: items[limit].ID}.String()
		items = items[:limit]
	}
	return items, next, nil
}

// itemCursor says where the next page starts by the ids of two items: the
// last of the page and the one that followed it. A cursor goes into the
// address, which is logged on the way, so it holds nothing a member typed.
// The zero value is the first page.
type itemCursor struct{ last, following uuid.UUID }

func (c itemCursor) String() string {
	return base64.RawURLEncoding.EncodeToString(append(c.last[:], c.following[:]...))
}

func readItemCursor(cursor string) (itemCursor, error) {
	if cursor == "" {
		return itemCursor{}, nil
	}
	raw, err := base64.RawURLEncoding.DecodeString(cursor)
	if err != nil || len(raw) != 2*len(uuid.UUID{}) {
		return itemCursor{}, ErrItemCursor
	}
	return itemCursor{last: uuid.UUID(raw[:len(uuid.UUID{})]), following: uuid.UUID(raw[len(uuid.UUID{}):])}, nil
}

// resume is the position the cursor's page starts after, from where its two
// items are in the order now: after the last one and before the following
// one, whichever comes first. So a rename or a deletion of one of them between
// two pages leaves none out: some may come again. If both are renamed, or one
// renamed and the other deleted, unchanged items can be left out: only reading
// again from the first page is sure to give them all. An item moved elsewhere
// keeps its position. An id that is not a current item (deleted, made up) is
// passed over; with neither, the list starts again from the first page.
func (s *ItemService) resume(ctx context.Context, c itemCursor) (store.ItemPosition, error) {
	var from store.ItemPosition
	found := false
	for _, anchor := range []struct {
		id     uuid.UUID
		before bool
	}{{c.last, false}, {c.following, true}} {
		if anchor.id == uuid.Nil {
			continue
		}
		item, err := s.Items.Get(ctx, anchor.id)
		if errors.Is(err, store.ErrNotFound) {
			continue
		}
		if err != nil {
			return store.ItemPosition{}, err
		}
		at := store.ItemPosition{NameKey: item.NameKey, ID: item.ID}
		if anchor.before {
			at.ID = previousID(at.ID)
		}
		if !found || cmp.Or(strings.Compare(at.NameKey, from.NameKey), bytes.Compare(at.ID[:], from.ID[:])) < 0 {
			from, found = at, true
		}
	}
	return from, nil
}

// previousID is the id just below this one in the order of ids.
func previousID(id uuid.UUID) uuid.UUID {
	for i := len(id) - 1; i >= 0; i-- {
		id[i]--
		if id[i] != 0xff {
			break
		}
	}
	return id
}

// itemNameKey is what lists order the item by: the first maxItemNameKey
// characters of its folded name. It is stored: a change to how names are
// folded needs a migration that makes the keys again.
func itemNameKey(name string) string {
	key := newFolder().fold(nil, name)
	return string(key[:min(len(key), maxItemNameKey)])
}

// ItemTasks finds the tasks that name an item (TaskService's NamingItem).
type ItemTasks interface {
	NamingItem(ctx context.Context, item uuid.UUID, read func(ctx context.Context) error) (tasks []ItemTask, more bool, err error)
}

// ItemDetail is an item and the current tasks that name it, at most
// MaxItemTasks of them.
type ItemDetail struct {
	store.Item
	Tasks     []ItemTask
	MoreTasks bool
}

// Get returns an item and the tasks that name it, read at one moment (see
// TaskService.NamingItem, whose ErrTasksBusy it returns), ErrItemNotFound when
// the item is not the household's or is deleted.
func (s *ItemService) Get(ctx context.Context, id uuid.UUID) (ItemDetail, error) {
	if _, ok := auth.From(ctx); !ok {
		return ItemDetail{}, errNotSignedIn
	}
	var detail ItemDetail
	var err error
	detail.Tasks, detail.MoreTasks, err = s.Tasks.NamingItem(ctx, id, func(ctx context.Context) error {
		var err error
		detail.Item, err = s.withPicture(ctx)(s.Items.Get(ctx, id))
		return itemRefusal(err)
	})
	if err != nil {
		return ItemDetail{}, err
	}
	return detail, nil
}

// addPictures gives each item the picture it has.
func (s *ItemService) addPictures(ctx context.Context, items []store.Item) error {
	if s.Pictures == nil {
		return nil
	}
	ids := make([]uuid.UUID, len(items))
	for i, item := range items {
		ids[i] = item.ID
	}
	pictures, err := s.Pictures.OfItems(ctx, ids)
	if err != nil {
		return err
	}
	for i, item := range items {
		if picture, ok := pictures[item.ID]; ok {
			items[i].Picture = &picture
		}
	}
	return nil
}

// withPicture is addPictures for the one item a repository call returned.
func (s *ItemService) withPicture(ctx context.Context) func(store.Item, error) (store.Item, error) {
	return func(item store.Item, err error) (store.Item, error) {
		if err != nil {
			return item, err
		}
		items := []store.Item{item}
		err = s.addPictures(ctx, items)
		return items[0], err
	}
}

// change is what every write has in common: the member, their limit, then one
// transaction under the lock on the places. An item's place
// cannot be deleted, nor its values changed by another request, between what
// fn reads and what it writes. fn returns whether it changed something; the
// open screens are told after the commit when it did. An invalid request (nil
// when it is not) is refused before the transaction, and counts against the
// limit.
func (s *ItemService) change(ctx context.Context, invalid error, fn func(ctx context.Context, member uuid.UUID, now time.Time) (bool, error)) (bool, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return false, errNotSignedIn
	}
	if err := allowed(ctx, s.Limiter, id.MemberID, LimitPlaceWrites); err != nil {
		return false, err
	}
	if invalid != nil {
		return false, invalid
	}
	var changed bool
	err := s.Tx.Do(ctx, func(ctx context.Context) error {
		if err := s.Places.Lock(ctx); errors.Is(err, store.ErrPlacesBusy) {
			return ErrItemsBusy
		} else if err != nil {
			return err
		}
		// Keeps the write from racing the removal of the member.
		if err := s.Members.Hold(ctx, id.MemberID); errors.Is(err, store.ErrNotFound) {
			return auth.ErrNotSignedIn
		} else if err != nil {
			return err
		}
		var err error
		// To the microsecond, the precision the database keeps.
		changed, err = fn(ctx, id.MemberID, s.Now().Truncate(time.Microsecond))
		return itemRefusal(err)
	})
	if err != nil {
		return false, err
	}
	if changed && s.Events != nil {
		s.Events.Publish(ctx, events.ToHousehold(), events.Message{Type: events.TypeItemsChanged})
	}
	return changed, nil
}

// itemRefusal maps what the storage refused to what a member is told.
func itemRefusal(err error) error {
	switch {
	case errors.Is(err, store.ErrNotFound):
		return ErrItemNotFound
	case errors.Is(err, store.ErrItemPlaceNotFound):
		return ErrItemPlaceNotFound
	case errors.Is(err, store.ErrQuantityOutOfRange):
		return ErrQuantityOutOfRange
	}
	return err
}

// Create adds an item to a place. It refuses a name, notes or an expiry date
// that cannot be used, a place that is not the household's
// (ErrItemPlaceNotFound) and a household that has MaxItems already
// (ErrTooManyItems).
func (s *ItemService) Create(ctx context.Context, n NewItem) (store.Item, error) {
	id, err := uuid.NewV7()
	if err != nil {
		return store.Item{}, fmt.Errorf("item id: %w", err)
	}
	name, nameErr := cleanItemName(n.Name)
	notes, notesErr := cleanItemNotes(n.Notes)
	invalid := cmp.Or(nameErr, notesErr, checkExpiry(n.ExpiresOn))
	item := store.Item{ID: id, PlaceID: n.PlaceID, Name: name, NameKey: itemNameKey(name), Notes: notes, Quantity: n.Quantity, Minimum: n.Minimum, ExpiresOn: n.ExpiresOn}
	_, err = s.change(ctx, invalid, func(ctx context.Context, _ uuid.UUID, now time.Time) (bool, error) {
		count, err := s.Items.Count(ctx)
		if err != nil {
			return false, err
		}
		if count >= MaxItems {
			return false, ErrTooManyItems
		}
		item, err = s.Items.Create(ctx, item, now)
		return true, err
	})
	if err != nil {
		return store.Item{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "item added", slog.String(observability.KeyItemID, item.ID.String()))
	return item, nil
}

// Update changes what the edit names of an item. An edit that changes
// nothing writes nothing.
func (s *ItemService) Update(ctx context.Context, id uuid.UUID, e ItemEdit) (store.Item, error) {
	var name, notes string
	var nameErr, notesErr, expiryErr error
	if e.Name != nil {
		name, nameErr = cleanItemName(*e.Name)
	}
	if e.Notes != nil {
		notes, notesErr = cleanItemNotes(*e.Notes)
	}
	if e.ExpiresOn != nil && !e.NoExpiry {
		expiryErr = checkExpiry(*e.ExpiresOn)
	}
	var item store.Item
	changed, err := s.change(ctx, cmp.Or(nameErr, notesErr, expiryErr), func(ctx context.Context, _ uuid.UUID, now time.Time) (bool, error) {
		old, err := s.withPicture(ctx)(s.Items.Get(ctx, id))
		if err != nil {
			return false, err
		}
		item = old
		if e.Name != nil {
			item.Name, item.NameKey = name, itemNameKey(name)
		}
		if e.Notes != nil {
			item.Notes = notes
		}
		item.Quantity = editedNumber(old.Quantity, e.Quantity, e.NoQuantity)
		item.Minimum = editedNumber(old.Minimum, e.Minimum, e.NoMinimum)
		switch {
		case e.NoExpiry:
			item.ExpiresOn = schedule.Date{}
		case e.ExpiresOn != nil:
			item.ExpiresOn = *e.ExpiresOn
		}
		if item.Name == old.Name && item.Notes == old.Notes && item.ExpiresOn == old.ExpiresOn &&
			sameNumber(item.Quantity, old.Quantity) && sameNumber(item.Minimum, old.Minimum) {
			return false, nil
		}
		item, err = s.Items.Update(ctx, item, now)
		item.Picture = old.Picture
		return true, err
	})
	if err != nil {
		return store.Item{}, err
	}
	if changed {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "item edited", slog.String(observability.KeyItemID, id.String()))
	}
	return item, nil
}

func editedNumber(old, sent *int, remove bool) *int {
	switch {
	case remove:
		return nil
	case sent != nil:
		return sent
	}
	return old
}

func sameNumber(a, b *int) bool { return a == b || a != nil && b != nil && *a == *b }

// ChangeQuantity adds delta to the item's quantity as it is stored at that
// moment. It refuses a zero delta (ErrNoQuantityChange), an item that is not
// counted (ErrNoQuantity) and a result outside 0 to store.MaxQuantity
// (ErrQuantityOutOfRange); then nothing changes.
func (s *ItemService) ChangeQuantity(ctx context.Context, id uuid.UUID, delta int) (store.Item, error) {
	var invalid error
	if delta == 0 {
		invalid = ErrNoQuantityChange
	}
	var item store.Item
	_, err := s.change(ctx, invalid, func(ctx context.Context, _ uuid.UUID, now time.Time) (bool, error) {
		var err error
		item, err = s.withPicture(ctx)(s.Items.ChangeQuantity(ctx, id, delta, now))
		if err == nil && item.Quantity == nil {
			return false, ErrNoQuantity
		}
		return true, err
	})
	if err != nil {
		return store.Item{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "item counted", slog.String(observability.KeyItemID, id.String()))
	return item, nil
}

// Move puts the item in another place, ErrItemPlaceNotFound when it is not
// the household's. Moving it to the place it is in changes nothing.
func (s *ItemService) Move(ctx context.Context, id, place uuid.UUID) (store.Item, error) {
	var item store.Item
	changed, err := s.change(ctx, nil, func(ctx context.Context, _ uuid.UUID, now time.Time) (bool, error) {
		var err error
		item, err = s.withPicture(ctx)(s.Items.Get(ctx, id))
		if err != nil || item.PlaceID == place {
			return false, err
		}
		picture := item.Picture
		item, err = s.Items.Move(ctx, id, place, now)
		item.Picture = picture
		return true, err
	})
	if err != nil {
		return store.Item{}, err
	}
	if changed {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "item moved", slog.String(observability.KeyItemID, id.String()))
	}
	return item, nil
}

// Delete deletes the item, and takes it off the tasks that name it. Its row is
// kept, marked; nothing in the app shows it again.
func (s *ItemService) Delete(ctx context.Context, id uuid.UUID) error {
	_, err := s.change(ctx, nil, func(ctx context.Context, member uuid.UUID, now time.Time) (bool, error) {
		return true, s.Items.Delete(ctx, id, member, now)
	})
	if err != nil {
		return err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "item deleted", slog.String(observability.KeyItemID, id.String()))
	return nil
}

// cleanItemName returns an item's name ready to store, under the rule of
// every one-line text members type (cleanLine).
func cleanItemName(name string) (string, error) {
	name, problem := cleanLine(name, maxItemNameChars)
	switch problem {
	case lineBlank:
		return "", ErrItemNameBlank
	case lineTooLong:
		return "", ErrItemNameTooLong
	case lineUnusable:
		return "", ErrItemNameUnusable
	}
	return name, nil
}

// cleanItemNotes returns notes ready to store, under the rule of a task's
// notes; empty is none.
func cleanItemNotes(notes string) (string, error) {
	notes, problem := cleanLines(notes, maxNotesChars)
	switch problem {
	case lineBlank, lineOK:
		return notes, nil
	case lineTooLong:
		return "", ErrItemNotesTooLong
	}
	return "", ErrItemNotesUnusable
}

// checkExpiry accepts any day, past ones too, from minExpiryYear on, and the
// zero date (none).
func checkExpiry(d schedule.Date) error {
	if !d.IsZero() && (!d.Valid() || d.Year < minExpiryYear) {
		return ErrItemExpiry
	}
	return nil
}
