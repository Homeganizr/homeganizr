package service_test

import (
	"context"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"
	"unicode"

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

// memPlaces is a household's places held in memory, the places of one parent
// in order. It refuses only what the service leaves to it: a taken name.
type memPlaces struct {
	places []store.Place
	locked int
	// lockErr is what Lock returns, when set.
	lockErr error
}

// rooms is the places directly under Home.
func (m *memPlaces) rooms() []store.Place {
	var out []store.Place
	for _, p := range m.places {
		if p.ParentID != nil && *p.ParentID == m.places[0].ID {
			out = append(out, p)
		}
	}
	return out
}

func (m *memPlaces) index(id uuid.UUID) int {
	return slices.IndexFunc(m.places, func(p store.Place) bool { return p.ID == id })
}

func (m *memPlaces) key(id uuid.UUID) string { return m.places[m.index(id)].NameKey }

func (m *memPlaces) Lock(context.Context) error { m.locked++; return m.lockErr }

func (m *memPlaces) List(context.Context) ([]store.Place, error) { return slices.Clone(m.places), nil }

func (m *memPlaces) CreateHome(_ context.Context, id uuid.UUID, name, key string, at time.Time) (store.Place, error) {
	m.places = append(m.places, store.Place{ID: id, Name: name, NameKey: key, CreatedAt: at, UpdatedAt: at})
	return m.places[0], nil
}

func (m *memPlaces) Create(_ context.Context, n store.NewPlace) (store.Place, error) {
	p := store.Place{ID: n.ID, ParentID: &n.ParentID, Name: n.Name, NameKey: n.NameKey, CreatedAt: n.CreatedAt, UpdatedAt: n.CreatedAt}
	m.places = append(m.places, p)
	return p, nil
}

func (m *memPlaces) Rename(_ context.Context, id uuid.UUID, name, key string, at time.Time) (store.Place, error) {
	p := &m.places[m.index(id)]
	p.Name, p.NameKey, p.UpdatedAt = name, key, at
	return *p, nil
}

func (m *memPlaces) Move(_ context.Context, id, parent uuid.UUID, at time.Time) (store.Place, error) {
	i := m.index(id)
	p := m.places[i]
	p.ParentID, p.UpdatedAt = &parent, at
	m.places = append(slices.Delete(m.places, i, i+1), p)
	return p, nil
}

func (m *memPlaces) Delete(_ context.Context, id, _ uuid.UUID, _ time.Time) error {
	i := m.index(id)
	up := m.places[i].ParentID
	m.places = slices.Delete(m.places, i, i+1)
	for j, p := range m.places {
		if p.ParentID != nil && *p.ParentID == id {
			m.places[j].ParentID = up
		}
	}
	return nil
}

func (m *memPlaces) Reorder(_ context.Context, _ uuid.UUID, ids []uuid.UUID, _ time.Time) error {
	for _, id := range ids {
		i := m.index(id)
		p := m.places[i]
		m.places = append(slices.Delete(m.places, i, i+1), p)
	}
	return nil
}

func (m *memPlaces) RoomOf(context.Context, uuid.UUID) (uuid.UUID, error) {
	return uuid.Nil, store.ErrNotFound // the task service's question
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

type placesFixture struct {
	svc       *service.PlaceService
	repo      *memPlaces
	pub       *recorded
	logs      *logtest.Recorder
	members   *memTasks
	household uuid.UUID
	home      uuid.UUID
}

func newPlacesFixture(t *testing.T) (placesFixture, context.Context) {
	t.Helper()
	logger, logs := logtest.New(t)
	hh := uuid.New()
	member := uuid.New()
	ctx := auth.With(observability.WithLogger(t.Context(), logger), auth.Identity{MemberID: member, HouseholdID: hh})
	members := newMemTasks()
	members.members[member] = true
	repo, pub := &memPlaces{}, &recorded{}
	home, _ := repo.CreateHome(ctx, uuid.New(), "Home", "home", fixedClock())
	return placesFixture{
		svc:  &service.PlaceService{Places: repo, Members: memMembers{members}, Tx: directTx{}, Now: fixedClock, Events: pub},
		repo: repo, pub: pub, logs: logs, members: members, household: hh, home: home.ID,
	}, ctx
}

func names(rooms []store.Place) []string {
	out := make([]string, len(rooms))
	for i, r := range rooms {
		out[i] = r.Name
	}
	return out
}

func TestRoomNameRules(t *testing.T) {
	long := strings.Repeat("é", 40)
	decomposed := strings.Repeat("e\u0301", 40) // 80 code points, 40 after normalising
	for name, tc := range map[string]struct {
		in   string
		want string // the stored name, or ""
		err  error
	}{
		"plain":                 {in: "Kitchen", want: "Kitchen"},
		"trimmed":               {in: "  Kitchen \u00a0\u3000", want: "Kitchen"},
		"inner spaces collapse": {in: "Guest  room", want: "Guest room"},
		"forty characters":      {in: long, want: long},
		"forty-one characters":  {in: long + "x", err: service.ErrPlaceNameTooLong},
		"forty around spaces":   {in: "  " + long + "  ", want: long},
		"forty-one trimmed":     {in: " " + long + "x ", err: service.ErrPlaceNameTooLong},
		"counted once normal":   {in: decomposed, want: long},
		"empty":                 {in: "", err: service.ErrPlaceNameBlank},
		"spaces only":           {in: "   ", err: service.ErrPlaceNameBlank},
		"zero width only":       {in: "\u200b\u200b", err: service.ErrPlaceNameUnusable},
		"joiners only":          {in: "\u200d\u200c", err: service.ErrPlaceNameUnusable},
		"joiner first":          {in: "\u200dKitchen", err: service.ErrPlaceNameUnusable},
		"joiner last":           {in: "Kitchen\u200c", err: service.ErrPlaceNameUnusable},
		"two joiners in a row":  {in: "Kit\u200d\u200dchen", err: service.ErrPlaceNameUnusable},
		"joiner by a space":     {in: "Guest \u200droom", err: service.ErrPlaceNameUnusable},
		"hidden joiner bits":    {in: "K" + strings.Repeat("i\u200d", 19), err: service.ErrPlaceNameUnusable},
		"heart on fire":         {in: "❤\ufe0f\u200d🔥", want: "❤\ufe0f\u200d🔥"},
		"tone and joiner":       {in: "👩🏽\u200d🍳 corner", want: "👩🏽\u200d🍳 corner"},
		"blank braille":         {in: "\u2800", err: service.ErrPlaceNameUnusable},
		"selector at start":     {in: "\ufe0fKitchen", err: service.ErrPlaceNameUnusable},
		"two selectors":         {in: "K\ufe0f\ufe0f", err: service.ErrPlaceNameUnusable},
		"selector after joiner": {in: "K\u200d\ufe0f", err: service.ErrPlaceNameUnusable},
		"text selector":         {in: "K\ufe0e", want: "K\ufe0e"},
		"emoji family":          {in: "👨\u200d👩\u200d👧\u200d👦", want: "👨\u200d👩\u200d👧\u200d👦"},
		"keycap":                {in: "1\ufe0f\u20e3", want: "1\ufe0f\u20e3"},
		"selector 1":            {in: "K\ufe00", err: service.ErrPlaceNameUnusable},
		"selector 15":           {in: "K\ufe0d", err: service.ErrPlaceNameUnusable},
		"supplement selector":   {in: "K\U000e0100", err: service.ErrPlaceNameUnusable},
		"hidden bytes":          {in: "K" + strings.Repeat("\ufe01", 38), err: service.ErrPlaceNameUnusable},
		"control character":     {in: "Kit\nchen", err: service.ErrPlaceNameUnusable},
		"null first":            {in: "\u0000Kitchen", err: service.ErrPlaceNameUnusable},
		"bell last":             {in: "Kitchen\u0007", err: service.ErrPlaceNameUnusable},
		"escape first":          {in: "\u001bKitchen", err: service.ErrPlaceNameUnusable},
		"tab first":             {in: "\tKitchen", err: service.ErrPlaceNameUnusable},
		"tab last":              {in: "Kitchen\t", err: service.ErrPlaceNameUnusable},
		"line feed first":       {in: "\nKitchen", err: service.ErrPlaceNameUnusable},
		"line feed last":        {in: "Kitchen\n", err: service.ErrPlaceNameUnusable},
		"carriage return last":  {in: "Kitchen\r\n", err: service.ErrPlaceNameUnusable},
		"vertical tab first":    {in: "\u000bKitchen", err: service.ErrPlaceNameUnusable},
		"form feed last":        {in: "Kitchen\u000c", err: service.ErrPlaceNameUnusable},
		"next line first":       {in: "\u0085Kitchen", err: service.ErrPlaceNameUnusable},
		"control behind spaces": {in: " \tKitchen ", err: service.ErrPlaceNameUnusable},
		"control before spaces": {in: " Kitchen\n ", err: service.ErrPlaceNameUnusable},
		"only a line feed":      {in: "\n", err: service.ErrPlaceNameUnusable},
		"line separator first":  {in: "\u2028Kitchen", err: service.ErrPlaceNameUnusable},
		"paragraph sep. last":   {in: "Kitchen\u2029", err: service.ErrPlaceNameUnusable},
		"bidirectional control": {in: "Kit\u202echen", err: service.ErrPlaceNameUnusable},
		"emoji with a joiner":   {in: "🛁\u200d🛁", want: "🛁\u200d🛁"},
		"emoji with selector":   {in: "☃\ufe0f", want: "☃\ufe0f"},
		"non-joiner allowed":    {in: "می\u200cخواهم", want: "می\u200cخواهم"},
		"normalised":            {in: "Cafe\u0301", want: "Café"},
		"zero width inside":     {in: "Kit\u200bchen", err: service.ErrPlaceNameUnusable},
		"soft hyphen":           {in: "Kit\u00adchen", err: service.ErrPlaceNameUnusable},
		"word joiner":           {in: "Kit\u2060chen", err: service.ErrPlaceNameUnusable},
		"byte order mark":       {in: "Kit\ufeffchen", err: service.ErrPlaceNameUnusable},
		"tag characters":        {in: "K\U000e0061\U000e0062\U000e007f", err: service.ErrPlaceNameUnusable},
		"line separator":        {in: "Kit\u2028chen", err: service.ErrPlaceNameUnusable},
		"paragraph separator":   {in: "Kit\u2029chen", err: service.ErrPlaceNameUnusable},
	} {
		t.Run(name, func(t *testing.T) {
			f, ctx := newPlacesFixture(t)
			room, err := f.svc.Create(ctx, f.home, tc.in)
			if tc.err != nil {
				assert.ErrorIs(t, err, tc.err)
				assert.Empty(t, f.repo.rooms())
				assert.Empty(t, f.pub.msgs, "nothing is published for a refusal")
				// Renaming follows the same rules.
				seed, err := f.svc.Create(ctx, f.home, "Seed")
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
	f, ctx := newPlacesFixture(t)
	for _, n := range []string{"Kitchen", "Hall", "Garage"} {
		_, err := f.svc.Create(ctx, f.home, n)
		require.NoError(t, err)
	}
	list, err := f.svc.List(ctx)
	require.NoError(t, err)
	assert.Equal(t, []string{"Home", "Kitchen", "Hall", "Garage"}, names(list))

	require.Len(t, f.pub.msgs, 3)
	assert.Equal(t, events.ToHousehold(f.household), f.pub.to[2], "the whole household hears of it")
	assert.Equal(t, events.TypePlacesChanged, f.pub.msgs[2].Type)
	assert.Nil(t, f.pub.msgs[2].Payload, "a signal only: the screens read the list again")
	assert.Equal(t, 3, f.repo.locked, "each add holds the household's lock")
}

func TestCreateRefusesTheNameAnotherRoomHas(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	_, err := f.svc.Create(ctx, f.home, "Kitchen")
	require.NoError(t, err)
	_, err = f.svc.Create(ctx, f.home, "  KITCHEN ")
	assert.ErrorIs(t, err, service.ErrPlaceNameTaken)
	assert.Len(t, f.pub.msgs, 1)
}

func TestTheHouseholdHoldsAtMostTwoThousandPlacesHomeIncluded(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	for i := range service.MaxPlaces - 1 {
		f.repo.places = append(f.repo.places, store.Place{ID: uuid.New(), ParentID: &f.home, Name: fmt.Sprint(i), NameKey: fmt.Sprint(i)})
	}
	require.Len(t, f.repo.places, 2000)
	_, err := f.svc.Create(ctx, f.home, "One too many")
	assert.ErrorIs(t, err, service.ErrTooManyPlaces)
	assert.Empty(t, f.pub.msgs, "the refusal publishes nothing")

	// Deleting one leaves space for one.
	require.NoError(t, f.svc.Delete(ctx, f.repo.places[1].ID))
	_, err = f.svc.Create(ctx, f.home, "One too many")
	require.NoError(t, err)
}

func TestRenameAllowsTheRoomsOwnNameInAnotherCase(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	k, err := f.svc.Create(ctx, f.home, "kitchen")
	require.NoError(t, err)
	h, err := f.svc.Create(ctx, f.home, "Hall")
	require.NoError(t, err)

	got, err := f.svc.Rename(ctx, k.ID, "Kitchen")
	require.NoError(t, err)
	assert.Equal(t, "Kitchen", got.Name)
	assert.Equal(t, k.ID, got.ID)
	_, err = f.svc.Rename(ctx, h.ID, "KITCHEN")
	assert.ErrorIs(t, err, service.ErrPlaceNameTaken)
	_, err = f.svc.Rename(ctx, uuid.New(), "Elsewhere")
	assert.ErrorIs(t, err, service.ErrPlaceNotFound)

	assert.Equal(t, events.TypePlacesChanged, f.pub.msgs[len(f.pub.msgs)-1].Type)
}

func TestDeleteRemovesTheRoomAndAnnouncesIt(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	k, _ := f.svc.Create(ctx, f.home, "Kitchen")
	_, _ = f.svc.Create(ctx, f.home, "Hall")
	require.NoError(t, f.svc.Delete(ctx, k.ID))
	assert.ErrorIs(t, f.svc.Delete(ctx, k.ID), service.ErrPlaceNotFound, "a second time it is gone")
	assert.Equal(t, events.TypePlacesChanged, f.pub.msgs[len(f.pub.msgs)-1].Type)
	assert.Len(t, f.pub.msgs, 3, "the refused delete announced nothing")
}

func TestReorderNeedsExactlyTheCurrentRooms(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	var ids []uuid.UUID
	for _, n := range []string{"Kitchen", "Hall", "Garage"} {
		r, err := f.svc.Create(ctx, f.home, n)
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
		_, err := f.svc.Reorder(ctx, f.home, order)
		assert.ErrorIs(t, err, service.ErrPlacesChanged, name)
	}
	list, _ := f.svc.List(ctx)
	assert.Equal(t, []string{"Home", "Kitchen", "Hall", "Garage"}, names(list), "a refused reorder changes nothing")
	assert.Len(t, f.pub.msgs, before, "and announces nothing")

	got, err := f.svc.Reorder(ctx, f.home, []uuid.UUID{g, k, h})
	require.NoError(t, err)
	assert.Equal(t, []string{"Garage", "Kitchen", "Hall"}, names(got))
	assert.Equal(t, events.TypePlacesChanged, f.pub.msgs[len(f.pub.msgs)-1].Type)
	assert.Nil(t, f.pub.msgs[len(f.pub.msgs)-1].Payload)
}

func TestReorderOfNoRoomsIsAllowed(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	got, err := f.svc.Reorder(ctx, f.home, nil)
	require.NoError(t, err)
	assert.Empty(t, got)
}

func TestRoomsNeedASignedInMember(t *testing.T) {
	f, _ := newPlacesFixture(t)
	ctx := t.Context()
	_, err := f.svc.List(ctx)
	assert.Error(t, err)
	_, err = f.svc.Create(ctx, f.home, "Kitchen")
	assert.Error(t, err)
	_, err = f.svc.Rename(ctx, uuid.New(), "Kitchen")
	assert.Error(t, err)
	assert.Error(t, f.svc.Delete(ctx, uuid.New()))
	_, err = f.svc.Reorder(ctx, f.home, nil)
	assert.Error(t, err)
	assert.Empty(t, f.repo.rooms())
}

func TestRoomChangesAreLoggedWithIdsOnly(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	const secret = "Secret Lair"
	k, err := f.svc.Create(ctx, f.home, secret)
	require.NoError(t, err)
	_, err = f.svc.Rename(ctx, k.ID, secret+" 2")
	require.NoError(t, err)
	_, err = f.svc.Reorder(ctx, f.home, []uuid.UUID{k.ID})
	require.NoError(t, err)
	require.NoError(t, f.svc.Delete(ctx, k.ID))

	for _, msg := range []string{"place added", "place renamed", "places reordered", "place deleted"} {
		line := f.logs.One(msg)
		assert.Equal(t, "INFO", line.Level, msg)
	}
	assert.Equal(t, k.ID.String(), f.logs.One("place added").Str(observability.KeyPlaceID))
	assert.NotContains(t, f.logs.Text(), "Secret")
}

func TestAnAbsentPublisherIsFine(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	f.svc.Events = nil
	_, err := f.svc.Create(ctx, f.home, "Kitchen")
	require.NoError(t, err)
}

// "The same name" is decided by the service, by Unicode case folding after
// normalising, not by the database's locale.
func TestRoomNamesAreTheSameByFoldingAndNormalising(t *testing.T) {
	for name, tc := range map[string]struct{ first, second string }{
		"accented capital":        {"Écurie", "écurie"},
		"all capitals":            {"Écurie", "ÉCURIE"},
		"composed and decomposed": {"Écurie", "E\u0301curie"},
		"decomposed in lower":     {"écurie", "E\u0301CURIE"},
		"sharp s":                 {"STRASSE", "straße"},
		"sharp s the other way":   {"Straße", "STRASSE"},
		"greek final sigma":       {"ΟΔΥΣΣΕΥΣ", "οδυσσευς"},
		"spaces around":           {"Kitchen", "  kitchen  "},
	} {
		t.Run(name, func(t *testing.T) {
			f, ctx := newPlacesFixture(t)
			first, err := f.svc.Create(ctx, f.home, tc.first)
			require.NoError(t, err)
			_, err = f.svc.Create(ctx, f.home, tc.second)
			assert.ErrorIs(t, err, service.ErrPlaceNameTaken)

			other, err := f.svc.Create(ctx, f.home, "Other")
			require.NoError(t, err)
			_, err = f.svc.Rename(ctx, other.ID, tc.second)
			assert.ErrorIs(t, err, service.ErrPlaceNameTaken, "renaming follows the same rule")

			// The room that has the name may write it in another case or form.
			got, err := f.svc.Rename(ctx, first.ID, tc.second)
			require.NoError(t, err)
			assert.Equal(t, first.ID, got.ID)
		})
	}
	// Different names stay different.
	f, ctx := newPlacesFixture(t)
	for _, n := range []string{"Écurie", "Ecurie", "Hall"} {
		_, err := f.svc.Create(ctx, f.home, n)
		require.NoError(t, err, n)
	}
}

// The invisible code points no real name needs are refused, whatever their
// category; every default-ignorable code point is in the list or is a joiner,
// a non-joiner, or U+FE0E and U+FE0F (which have their own rules).
func TestInvisibleCharactersAreRefusedInRoomNames(t *testing.T) {
	for name, r := range map[string]rune{
		"hangul choseong filler":    0x115F,
		"hangul jungseong filler":   0x1160,
		"hangul filler":             0x3164,
		"halfwidth hangul filler":   0xFFA0,
		"combining grapheme joiner": 0x034F,
		"blank braille":             0x2800,
		"khmer inherent vowel aq":   0x17B4,
		"khmer inherent vowel aa":   0x17B5,
		"mongolian selector 1":      0x180B,
		"mongolian selector 3":      0x180D,
		"mongolian vowel separator": 0x180E,
		"mongolian selector 4":      0x180F,
		"arabic letter mark":        0x061C,
		"invisible times":           0x2062,
		"unassigned ignorable":      0x2065,
		"unassigned specials":       0xFFF0,
		"shorthand format control":  0x1BCA0,
		"musical format control":    0x1D173,
		"language tag":              0xE0001,
		"unassigned tag block":      0xE0FFF,
	} {
		for where, in := range map[string]string{"inside": "Kit" + string(r) + "chen", "after": "Kitchen" + string(r), "alone": string(r)} {
			f, ctx := newPlacesFixture(t)
			_, err := f.svc.Create(ctx, f.home, in)
			require.Error(t, err, name+" "+where)
			assert.Contains(t, []error{service.ErrPlaceNameUnusable, service.ErrPlaceNameBlank}, err, name+" "+where)
			assert.Empty(t, f.repo.rooms())
		}
	}
	// Names with those characters in them are refused, not just the lists
	// above: every code point of the Unicode tables for ignorables and
	// variation selectors, bar the ones that are allowed in their place.
	allowed := map[rune]bool{0x200C: true, 0x200D: true, 0xFE0E: true, 0xFE0F: true}
	tables := []*unicode.RangeTable{unicode.Other_Default_Ignorable_Code_Point, unicode.Variation_Selector, unicode.Cf}
	f, ctx := newPlacesFixture(t)
	for _, tab := range tables {
		for r := rune(0); r <= unicode.MaxRune; r++ {
			if !unicode.Is(tab, r) || allowed[r] {
				continue
			}
			if _, err := f.svc.Create(ctx, f.home, "Kit"+string(r)+"chen"); err == nil {
				t.Fatalf("U+%04X is accepted in a room name", r)
			}
		}
	}
	assert.Empty(t, f.repo.rooms())
}

// A name differing only by what cannot be seen (a joiner that is allowed in
// a name, a selector) is the same name as the one without it.
func TestInvisibleJoinersAndSelectorsDoNotMakeAnotherRoom(t *testing.T) {
	for name, tc := range map[string]struct{ first, second string }{
		"non-joiner inside":     {"Kitchen", "Kit\u200cchen"},
		"joiner inside":         {"Kitchen", "Kit\u200dchen"},
		"selector after":        {"Kitchen", "Kitchen\ufe0f"},
		"text selector after":   {"Kitchen", "Kitchen\ufe0e"},
		"selector in the first": {"Kitchen\ufe0f", "KITCHEN"},
		"emoji joiner":          {"Bath 🛁🛁", "Bath 🛁\u200d🛁"},
		"both":                  {"Kit\u200dchen\ufe0f", "Kit\u200cchen"},
		"accent over a joiner":  {"Écurie", "E\u200d\u0301curie"},
		"no-break space":        {"Living room", "Living\u00a0room"},
		"thin space":            {"Living room", "Living\u2009room"},
		"ideographic space":     {"Living room", "Living\u3000room"},
		"double space":          {"Living room", "Living  room"},
		"mixed run of spaces":   {"Living room", "Living \u00a0\u2009room"},
	} {
		t.Run(name, func(t *testing.T) {
			f, ctx := newPlacesFixture(t)
			_, err := f.svc.Create(ctx, f.home, tc.first)
			require.NoError(t, err)
			_, err = f.svc.Create(ctx, f.home, tc.second)
			assert.ErrorIs(t, err, service.ErrPlaceNameTaken)
		})
	}
}

func TestSpacesInTheStoredNameAreOrdinaryAndSingle(t *testing.T) {
	for in, want := range map[string]string{
		"Living\u00a0room":         "Living room",
		"Living\u2009\u2009room":   "Living room",
		"\u3000Living  room\u00a0": "Living room",
		"Living \u202f room":       "Living room",
	} {
		f, ctx := newPlacesFixture(t)
		room, err := f.svc.Create(ctx, f.home, in)
		require.NoError(t, err)
		assert.Equal(t, want, room.Name)
		assert.Equal(t, "living room", f.repo.key(room.ID))
	}
	f, ctx := newPlacesFixture(t)
	_, err := f.svc.Create(ctx, f.home, "Living\troom")
	assert.ErrorIs(t, err, service.ErrPlaceNameUnusable, "a tab stays refused")
}

func TestTheStoredNameIsNormalisedAndTheKeyIsFolded(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	room, err := f.svc.Create(ctx, f.home, "  E\u0301CURIE ")
	require.NoError(t, err)
	assert.Equal(t, "\u00c9CURIE", room.Name, "the name as typed, normalised and trimmed")
	assert.Equal(t, "\u00e9curie", f.repo.key(room.ID), "the key is folded")
}

func TestARoomsBusyLockIsNotAFailure(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	k, err := f.svc.Create(ctx, f.home, "Kitchen")
	require.NoError(t, err)
	before := len(f.pub.msgs)
	f.repo.lockErr = store.ErrPlacesBusy
	_, err = f.svc.Create(ctx, f.home, "Hall")
	assert.ErrorIs(t, err, service.ErrPlacesBusy)
	assert.ErrorIs(t, f.svc.Delete(ctx, k.ID), service.ErrPlacesBusy)
	_, err = f.svc.Reorder(ctx, f.home, []uuid.UUID{k.ID})
	assert.ErrorIs(t, err, service.ErrPlacesBusy)
	assert.Len(t, f.pub.msgs, before, "nothing is announced")
	assert.Len(t, f.repo.rooms(), 1)
}

func TestRoomWritesAreLimitedPerMember(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	f.svc.Limiter = service.NewMemberLimiter(60, 3, fixedClock)
	k, err := f.svc.Create(ctx, f.home, "Kitchen")
	require.NoError(t, err)
	_, err = f.svc.Rename(ctx, k.ID, "Kitchen 2")
	require.NoError(t, err)
	_, err = f.svc.Reorder(ctx, f.home, []uuid.UUID{k.ID})
	require.NoError(t, err)

	var tooMany *service.TooManyError
	_, err = f.svc.Create(ctx, f.home, "Hall")
	require.ErrorAs(t, err, &tooMany)
	assert.Equal(t, service.LimitPlaceWrites, tooMany.Limit)
	assert.Positive(t, tooMany.RetryAfter)
	_, err = f.svc.Rename(ctx, k.ID, "Kitchen 3")
	assert.ErrorAs(t, err, &tooMany)
	assert.ErrorAs(t, f.svc.Delete(ctx, k.ID), &tooMany)
	_, err = f.svc.Reorder(ctx, f.home, []uuid.UUID{k.ID})
	assert.ErrorAs(t, err, &tooMany)
	assert.Len(t, f.repo.rooms(), 1, "a limited request changes nothing")

	// Reading is not limited, and another member has a bucket of their own.
	_, err = f.svc.List(ctx)
	assert.NoError(t, err)
	otherID := uuid.New()
	f.members.members[otherID] = true
	other := auth.With(ctx, auth.Identity{MemberID: otherID, HouseholdID: f.household})
	_, err = f.svc.Create(other, f.home, "Hall")
	assert.NoError(t, err)
}

// tasksLockSpy is the household's lock on its tasks, recording when it is
// taken against the rooms removed.
type tasksLockSpy struct {
	places *memPlaces
	// roomsLeft is how many rooms there were when the lock was taken.
	roomsLeft []int
	err       error
}

func (s *tasksLockSpy) Lock(context.Context) error {
	s.roomsLeft = append(s.roomsLeft, len(s.places.rooms()))
	return s.err
}

// Removing a room writes its tasks' rows (they are left without a room), so
// it takes the tasks' lock before it touches the room: the order every task
// change takes its locks in, so that the two never wait on each other.
func TestDeleteTakesTheTasksLockBeforeTheRoom(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	spy := &tasksLockSpy{places: f.repo}
	f.svc.Tasks = spy
	kitchen, err := f.svc.Create(ctx, f.home, "Kitchen")
	require.NoError(t, err)
	require.Empty(t, spy.roomsLeft, "adding a room does not touch tasks")

	require.NoError(t, f.svc.Delete(ctx, kitchen.ID))
	assert.Equal(t, []int{1}, spy.roomsLeft, "taken once, while the room was still there")

	hall, err := f.svc.Create(ctx, f.home, "Hall")
	require.NoError(t, err)
	spy.err = store.ErrTasksBusy
	assert.ErrorIs(t, f.svc.Delete(ctx, hall.ID), service.ErrPlacesBusy)
	assert.Len(t, f.repo.rooms(), 1, "nothing removed")
}

// chain adds places one inside the other, starting inside parent.
func (f placesFixture) chain(ctx context.Context, t *testing.T, parent uuid.UUID, names ...string) []uuid.UUID {
	t.Helper()
	var ids []uuid.UUID
	for _, n := range names {
		p, err := f.svc.Create(ctx, parent, n)
		require.NoError(t, err, n)
		parent = p.ID
		ids = append(ids, p.ID)
	}
	return ids
}

func TestTheListIsTheTreeFromHomeDown(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	garage := f.chain(ctx, t, f.home, "Garage", "Cupboard", "Shelf")
	f.chain(ctx, t, f.home, "Kitchen", "Drawer")
	f.chain(ctx, t, garage[0], "Bench")
	list, err := f.svc.List(ctx)
	require.NoError(t, err)
	assert.Equal(t, []string{"Home", "Garage", "Cupboard", "Shelf", "Bench", "Kitchen", "Drawer"}, names(list))
	assert.Nil(t, list[0].ParentID)
	assert.Equal(t, &garage[1], list[3].ParentID)
}

func TestTheSameNameIsRefusedInsideOneParentOnly(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	garage := f.chain(ctx, t, f.home, "Garage", "Shelf")
	kitchen := f.chain(ctx, t, f.home, "Kitchen", "Shelf")
	_, err := f.svc.Create(ctx, garage[0], "SHELF")
	assert.ErrorIs(t, err, service.ErrPlaceNameTaken)
	_, err = f.svc.Move(ctx, kitchen[1], garage[0])
	assert.ErrorIs(t, err, service.ErrPlaceNameTaken)
	home, err := f.svc.Rename(ctx, f.home, "Kitchen")
	require.NoError(t, err, "Home can be renamed, and has no place beside it")
	assert.Equal(t, "Kitchen", home.Name)
}

func TestAddingAndMovingStopAtTenPlaces(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	path := f.chain(ctx, t, f.home, "2", "3", "4", "5", "6", "7", "8", "9", "10")
	_, err := f.svc.Create(ctx, path[8], "11")
	assert.ErrorIs(t, err, service.ErrPlaceTooDeep)

	// A place of three levels fits under the 7th of a path, not the 8th.
	three := f.chain(ctx, t, f.home, "a", "b", "c")
	before := len(f.pub.msgs)
	_, err = f.svc.Move(ctx, three[0], path[6]) // the 8th place, Home included
	assert.ErrorIs(t, err, service.ErrPlaceTooDeep)
	assert.Len(t, f.pub.msgs, before)
	moved, err := f.svc.Move(ctx, three[0], path[5])
	require.NoError(t, err)
	assert.Equal(t, &path[5], moved.ParentID)
	assert.Len(t, f.pub.msgs, before+1)
	assert.Equal(t, events.TypePlacesChanged, f.pub.msgs[before].Type)
}

func TestMoveRefusals(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	path := f.chain(ctx, t, f.home, "Garage", "Cupboard", "Shelf")
	before := len(f.pub.msgs)
	for name, tc := range map[string]struct {
		id, to uuid.UUID
		err    error
	}{
		"into itself":             {path[0], path[0], service.ErrPlaceInsideItself},
		"into a place inside it":  {path[0], path[2], service.ErrPlaceInsideItself},
		"Home":                    {f.home, path[0], service.ErrHomeIsFixed},
		"an unknown place":        {uuid.New(), path[0], service.ErrPlaceNotFound},
		"into an unknown place":   {path[0], uuid.New(), service.ErrParentNotFound},
		"where it already is, ok": {path[2], path[1], nil},
	} {
		_, err := f.svc.Move(ctx, tc.id, tc.to)
		if tc.err == nil {
			assert.NoError(t, err, name)
			continue
		}
		assert.ErrorIs(t, err, tc.err, name)
	}
	assert.Len(t, f.pub.msgs, before, "nothing changed, nothing announced")
	assert.Empty(t, f.logs.Find("place moved"))
}

func TestDeleteMovesWhatIsInsideUpOrIsRefused(t *testing.T) {
	f, ctx := newPlacesFixture(t)
	garage := f.chain(ctx, t, f.home, "Garage", "Cupboard", "Shelf")
	require.NoError(t, f.svc.Delete(ctx, garage[1]))
	list, _ := f.svc.List(ctx)
	assert.Equal(t, []string{"Home", "Garage", "Shelf"}, names(list))
	assert.Equal(t, &garage[0], list[2].ParentID)

	assert.ErrorIs(t, f.svc.Delete(ctx, f.home), service.ErrHomeIsFixed)

	// "Garage" holding a "KITCHEN" beside "Kitchen": it would meet its name.
	f.chain(ctx, t, f.home, "Kitchen")
	f.chain(ctx, t, garage[0], "KITCHEN")
	assert.ErrorIs(t, f.svc.Delete(ctx, garage[0]), service.ErrMovedUpNameTaken)
	list, _ = f.svc.List(ctx)
	assert.Len(t, list, 5, "nothing was deleted")

	// The deleted place's own name does not count.
	box := f.chain(ctx, t, f.home, "Box", "Box")
	require.NoError(t, f.svc.Delete(ctx, box[0]))
}
