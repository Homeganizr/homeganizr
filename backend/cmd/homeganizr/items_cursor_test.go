package main

import (
	"encoding/base64"
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

func (p placesAPI) itemPage(t *testing.T, place uuid.UUID, query string) gen.Items {
	t.Helper()
	return decodeAs[gen.Items](t, p.do(t, http.MethodGet, "/api/v1/places/"+place.String()+"/items"+query, ""), http.StatusOK)
}

// rawCursor is a cursor of this form, whoever made it.
func rawCursor(last, following uuid.UUID) string {
	return base64.RawURLEncoding.EncodeToString(append(last[:], following[:]...))
}

func itemNames(p gen.Items) []string {
	names := make([]string, len(p.Items))
	for i, item := range p.Items {
		names[i] = item.Name
	}
	return names
}

// A cursor goes into the address, and addresses are logged on the way: it is
// two item ids and nothing else, so nothing a member typed.
func TestAnItemCursorHoldsNothingAMemberTyped(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	var ids []uuid.UUID
	for _, name := range []string{"Passport", "Spare keys", "Zebra mask"} {
		ids = append(ids, api.addItem(t, home, name, `,"notes":"under the stairs"`).Id)
	}
	query := "?limit=1"
	for i := range 2 {
		p := api.itemPage(t, home, query)
		require.NotNil(t, p.NextCursor)
		assert.Equal(t, rawCursor(ids[i], ids[i+1]), *p.NextCursor)
		query = "?limit=1&cursor=" + *p.NextCursor
	}
	assert.Nil(t, api.itemPage(t, home, query).NextCursor)
}

// What is renamed, moved, deleted or added between two pages leaves none of
// the other items out.
func TestItemPagesHoldWhileTheListChanges(t *testing.T) {
	t.Parallel()
	const last, following = "Bread", "Cocoa" // the two items the cursor is made of
	rename := func(name, to string) func(*testing.T, placesAPI, map[string]uuid.UUID) {
		return func(t *testing.T, api placesAPI, ids map[string]uuid.UUID) {
			require.Equal(t, http.StatusOK, api.do(t, http.MethodPatch, itemPath(ids[name]), `{"name":"`+to+`"}`).Code)
		}
	}
	remove := func(names ...string) func(*testing.T, placesAPI, map[string]uuid.UUID) {
		return func(t *testing.T, api placesAPI, ids map[string]uuid.UUID) {
			for _, name := range names {
				require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPath(ids[name]), "").Code)
			}
		}
	}
	move := func(name string) func(*testing.T, placesAPI, map[string]uuid.UUID) {
		return func(t *testing.T, api placesAPI, ids map[string]uuid.UUID) {
			require.Equal(t, http.StatusOK, api.moveItem(t, ids[name], api.create(t, "Shed").Id).Code)
		}
	}
	for name, test := range map[string]struct {
		change func(*testing.T, placesAPI, map[string]uuid.UUID)
		want   []string // the second page and those after it
	}{
		"nothing":                        {func(*testing.T, placesAPI, map[string]uuid.UUID) {}, []string{"Cocoa", "Dates", "Eggs"}},
		"last renamed to the end":        {rename(last, "Zest"), []string{"Cocoa", "Dates", "Eggs", "Zest"}},
		"last renamed to the start":      {rename(last, "Aaa"), []string{"Apple", "Cocoa", "Dates", "Eggs"}},
		"following renamed to the end":   {rename(following, "Zest"), []string{"Dates", "Eggs", "Zest"}},
		"following renamed to the start": {rename(following, "Aaa"), []string{"Aaa", "Apple", "Bread", "Dates", "Eggs"}},
		"last deleted":                   {remove(last), []string{"Cocoa", "Dates", "Eggs"}},
		"following deleted":              {remove(following), []string{"Dates", "Eggs"}},
		"both deleted":                   {remove(last, following), []string{"Apple", "Dates", "Eggs"}},
		"last moved":                     {move(last), []string{"Cocoa", "Dates", "Eggs"}},
		"following moved":                {move(following), []string{"Dates", "Eggs"}},
		"items added": {func(t *testing.T, api placesAPI, _ map[string]uuid.UUID) {
			api.addItem(t, api.home(t), "Ant trap", "")
			api.addItem(t, api.home(t), "Butter", "")
		}, []string{"Butter", "Cocoa", "Dates", "Eggs"}},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			s := newAppStack(t, appConfig(testHTTPConfig()))
			api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
			home := api.home(t)
			ids := map[string]uuid.UUID{}
			for _, name := range []string{"Apple", "Bread", "Cocoa", "Dates", "Eggs"} {
				ids[name] = api.addItem(t, home, name, "").Id
			}
			first := api.itemPage(t, home, "?limit=2")
			require.Equal(t, []string{"Apple", last}, itemNames(first))
			test.change(t, api, ids)

			var got []string
			for cursor := first.NextCursor; cursor != nil; {
				p := api.itemPage(t, home, "?limit=2&cursor="+*cursor)
				got, cursor = append(got, itemNames(p)...), p.NextCursor
				require.Less(t, len(got), 20, "paging ends")
			}
			assert.Equal(t, test.want, got)
		})
	}
}

// An id that is not a current item of the household is passed over, whoever it
// belongs to: nothing tells another household's apart from a made-up one.
func TestAForgedOrForeignItemCursorStartsAgain(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	ada := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	bea := placesAPI{s, s.createHousehold(t, "bea@example.com", "en")}
	ada.addItem(t, ada.home(t), "Passport", "")
	ada.addItem(t, ada.home(t), "Spare keys", "")
	theirs := ada.itemPage(t, ada.home(t), "?limit=1")
	require.NotNil(t, theirs.NextCursor)
	home := bea.home(t)
	for _, name := range []string{"Apple", "Zest"} {
		bea.addItem(t, home, name, "")
	}
	highest := uuid.UUID{}
	for i := range highest {
		highest[i] = 0xff
	}
	for name, cursor := range map[string]string{
		"another household's": *theirs.NextCursor,
		"made up":             rawCursor(uuid.New(), uuid.New()),
		"all zeros":           rawCursor(uuid.Nil, uuid.Nil),
		"all ones":            rawCursor(highest, highest),
	} {
		assert.Equal(t, []string{"Apple", "Zest"}, itemNames(bea.itemPage(t, home, "?cursor="+cursor)), name)
	}
	// Their ids do not move a position in this household's list.
	mine := bea.itemPage(t, home, "?limit=1")
	assert.Equal(t, []string{"Zest"}, itemNames(bea.itemPage(t, home, "?cursor="+*mine.NextCursor)))
	// Nor does their cursor open their place.
	requireRefusal(t, bea.do(t, http.MethodGet, "/api/v1/places/"+ada.home(t).String()+"/items?cursor="+*theirs.NextCursor, ""),
		http.StatusNotFound, "place_not_found")
}
