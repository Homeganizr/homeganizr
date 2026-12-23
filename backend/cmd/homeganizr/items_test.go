package main

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

func decodeAs[T any](t *testing.T, rec *httptest.ResponseRecorder, status int) T {
	t.Helper()
	require.Equal(t, status, rec.Code, rec.Body.String())
	var v T
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &v), rec.Body.String())
	return v
}

const itemsPath = "/api/v1/items"

func itemPath(id uuid.UUID) string { return itemsPath + "/" + id.String() }

// itemBody is a creation in place with more fields, given as JSON.
func itemBody(place uuid.UUID, name, more string) string {
	quoted, _ := json.Marshal(name)
	return `{"place_id":"` + place.String() + `","name":` + string(quoted) + more + `}`
}

func (p placesAPI) addItem(t *testing.T, place uuid.UUID, name, more string) gen.Item {
	t.Helper()
	return decodeAs[gen.Item](t, p.do(t, http.MethodPost, itemsPath, itemBody(place, name, more)), http.StatusCreated)
}

func (p placesAPI) itemsIn(t *testing.T, place uuid.UUID) []string {
	t.Helper()
	names := []string{}
	for _, item := range decodeAs[gen.Items](t, p.do(t, http.MethodGet, "/api/v1/places/"+place.String()+"/items", ""), http.StatusOK).Items {
		assert.Equal(t, place, item.PlaceId)
		names = append(names, item.Name)
	}
	return names
}

func (p placesAPI) count(t *testing.T, id uuid.UUID, delta int) *httptest.ResponseRecorder {
	t.Helper()
	return p.do(t, http.MethodPost, itemPath(id)+"/quantity-changes", fmt.Sprintf(`{"delta":%d}`, delta))
}

func (p placesAPI) moveItem(t *testing.T, id, place uuid.UUID) *httptest.ResponseRecorder {
	t.Helper()
	return p.do(t, http.MethodPut, itemPath(id)+"/place", `{"place_id":"`+place.String()+`"}`)
}

func (p placesAPI) search(t *testing.T, text string) *httptest.ResponseRecorder {
	t.Helper()
	return p.do(t, http.MethodGet, "/api/v1/search?q="+url.QueryEscape(text), "")
}

// found lists what a search finds, each as "kind Home > ... : name".
func (p placesAPI) found(t *testing.T, text string) []string {
	t.Helper()
	out := []string{}
	for _, r := range decodeAs[gen.SearchResults](t, p.search(t, text), http.StatusOK).Results {
		names := make([]string, len(r.Path))
		for i, step := range r.Path {
			names[i] = step.Name
		}
		out = append(out, string(r.Kind)+" "+strings.Join(names, " > ")+" : "+r.Name)
	}
	return out
}

func TestItemsFromAddingToDeleting(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	garage := api.create(t, "Garage")

	assert.JSONEq(t, `{"items":[]}`, api.do(t, http.MethodGet, "/api/v1/places/"+home.String()+"/items", "").Body.String())
	drill := api.addItem(t, garage.Id, "  Drill   18V ", `,"notes":" In the box.\r\nCharger too. ","quantity":0,"minimum":1,"expires_on":"2020-02-29"`)
	raw := api.do(t, http.MethodGet, itemPath(drill.Id), "").Body.String()
	assert.JSONEq(t, `{"id":"`+drill.Id.String()+`","place_id":"`+garage.Id.String()+`","name":"Drill 18V","notes":"In the box.\nCharger too.",
		"quantity":0,"minimum":1,"expires_on":"2020-02-29"}`, raw, "cleaned; a day that has passed is accepted")
	bare := api.addItem(t, home, "Tent", `,"notes":"  "`)
	assert.JSONEq(t, `{"id":"`+bare.Id.String()+`","place_id":"`+home.String()+`","name":"Tent"}`, api.do(t, http.MethodGet, itemPath(bare.Id), "").Body.String())

	// By name, ignoring case and accents; the same name twice; no notes.
	api.addItem(t, garage.Id, "Écrous", "")
	api.addItem(t, garage.Id, "eau", "")
	api.addItem(t, garage.Id, "Drill 18V", "")
	assert.Equal(t, []string{"Drill 18V", "Drill 18V", "eau", "Écrous"}, api.itemsIn(t, garage.Id))
	assert.NotContains(t, api.do(t, http.MethodGet, "/api/v1/places/"+garage.Id.String()+"/items", "").Body.String(), "notes")

	// An edit changes what it names and nothing else.
	edit := func(body string) gen.Item {
		t.Helper()
		return decodeAs[gen.Item](t, api.do(t, http.MethodPatch, itemPath(drill.Id), body), http.StatusOK)
	}
	want := drill
	want.Name = "Drill"
	assert.Equal(t, want, edit(`{"name":" Drill "}`))
	want.Quantity = new(4)
	assert.Equal(t, want, edit(`{"quantity":4}`))
	assert.Equal(t, want, edit(`{}`))
	want.Notes, want.Quantity, want.Minimum, want.ExpiresOn = nil, nil, nil, nil
	assert.Equal(t, want, edit(`{"notes":"","no_quantity":true,"quantity":7,"no_minimum":true,"no_expiry":true}`))

	// A move changes the place alone; a move of the place takes it along.
	want.PlaceId = home
	assert.Equal(t, want, decodeAs[gen.Item](t, api.moveItem(t, drill.Id, home), http.StatusOK))
	assert.Equal(t, []string{"Drill", "Tent"}, api.itemsIn(t, home))
	shelf := api.add(t, garage.Id, "Shelf")
	require.Equal(t, http.StatusOK, api.moveItem(t, drill.Id, shelf.Id).Code)
	require.Equal(t, http.StatusOK, api.move(t, shelf.Id, home).Code)
	assert.Equal(t, []string{"Drill"}, api.itemsIn(t, shelf.Id))

	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPath(drill.Id), "").Code)
	assert.Empty(t, api.itemsIn(t, shelf.Id))
	requireRefusal(t, api.do(t, http.MethodGet, itemPath(drill.Id), ""), http.StatusNotFound, "item_not_found")
	requireRefusal(t, api.do(t, http.MethodDelete, itemPath(drill.Id), ""), http.StatusNotFound, "item_not_found")

	assert.Equal(t, drill.Id.String(), s.logs.Find("item deleted")[0].Str(observability.KeyItemID))
	for _, private := range []string{"Drill", "Charger", "Tent"} {
		assert.NotContains(t, s.logs.Text(), private, "logged with ids, never what a member typed")
	}
}

// A place's items come one bounded page at a time, by name whatever the case
// and accents, however long the names are once folded.
func TestItemsAreListedInPages(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	page := func(query string) gen.Items {
		t.Helper()
		return decodeAs[gen.Items](t, api.do(t, http.MethodGet, "/api/v1/places/"+home.String()+"/items"+query, ""), http.StatusOK)
	}
	long := strings.Repeat("\U00020000", 120) // the longest cursor there can be
	expands := strings.Repeat("\u33C2", 120)  // each character is "a.m."
	names := []string{expands, "Banane", "beurre", "Éclair", "eau", "Écran", "echelle", long}
	for _, name := range names {
		api.addItem(t, home, name, "")
	}
	want := []string{expands, "Banane", "beurre", "eau", "echelle", "Éclair", "Écran", long}
	for limit := 1; limit <= 9; limit++ {
		var got []string
		query := fmt.Sprintf("?limit=%d", limit)
		for next := query; next != ""; {
			p := page(next)
			require.LessOrEqual(t, len(p.Items), limit)
			for _, item := range p.Items {
				got = append(got, item.Name)
			}
			next = ""
			if p.NextCursor != nil {
				require.Len(t, p.Items, limit)
				next = query + "&cursor=" + *p.NextCursor
			}
		}
		assert.Equal(t, want, got, "pages of %d", limit)
	}
	// A renamed item is found at its new place in the order.
	first := page("?limit=1").Items[0]
	require.Equal(t, http.StatusOK, api.do(t, http.MethodPatch, itemPath(first.Id), `{"name":"CREME"}`).Code)
	assert.Equal(t, "CREME", page("").Items[2].Name)

	// 200 when nothing is asked for, and never more.
	_, err := s.superuser.Exec(t.Context(), `INSERT INTO items (id, household_id, place_id, name, name_key, created_at, updated_at)
		SELECT gen_random_uuid(), p.household_id, p.id, 'Item ' || n, 'item ' || n, now(), now() FROM places p, generate_series(1, 400) AS n`)
	require.NoError(t, err)
	all := page("")
	assert.Len(t, all.Items, 200)
	assert.Len(t, page("?cursor="+*all.NextCursor).Items, 200)

	bad := func(raw string) string { return "cursor=" + base64.RawURLEncoding.EncodeToString([]byte(raw)) }
	id := strings.Repeat("i", 16)
	for _, query := range []string{
		"limit=0", "limit=201", "limit=x", "cursor=", "cursor=%20", "cursor=abc", "cursor=" + strings.Repeat("a", 701),
		bad("short"), bad(id + "\x00"), bad(id + "\xff"), bad(id + strings.Repeat("x", 121)),
	} {
		requireRefusal(t, api.do(t, http.MethodGet, "/api/v1/places/"+home.String()+"/items?"+query, ""), http.StatusBadRequest, "invalid_request")
	}
}

func TestItemRefusals(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.MaxBodyBytes = 1 << 20 // the default: the longest notes fit
	s := newAppStack(t, cfg)
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "fr")}
	home := api.home(t)
	item := api.addItem(t, home, "Perceuse", `,"quantity":5`)
	other := api.addItem(t, home, "Tente", "")

	for name, body := range map[string]string{
		"no place":          `{"name":"x"}`,
		"no name":           `{"place_id":"` + home.String() + `"}`,
		"unknown field":     itemBody(home, "x", `,"colour":"red"`),
		"too many":          itemBody(home, "x", `,"quantity":10000`),
		"less than none":    itemBody(home, "x", `,"quantity":-1`),
		"half an item":      itemBody(home, "x", `,"quantity":1.5`),
		"a minimum too big": itemBody(home, "x", `,"minimum":10000`),
		"not a date":        itemBody(home, "x", `,"expires_on":"2027-02-30"`),
		"far too long":      itemBody(home, strings.Repeat("x", 601), ""),
	} {
		t.Run(name, func(t *testing.T) {
			requireRefusal(t, api.do(t, http.MethodPost, itemsPath, body), http.StatusBadRequest, "invalid_request")
		})
	}
	for name, tc := range map[string]struct {
		more, code string
		id         i18n.MessageID
	}{
		`{"name":"  "}`:   {code: "invalid_name", id: i18n.ErrorInvalidItemNameBlank},
		`{"name":"a\tb"}`: {code: "invalid_name", id: i18n.ErrorInvalidItemNameCharacters},
		`{"name":"` + strings.Repeat("x", 121) + `"}`:   {code: "invalid_name", id: i18n.ErrorInvalidItemNameTooLong},
		`{"notes":"` + strings.Repeat("x", 2001) + `"}`: {code: "invalid_notes", id: i18n.ErrorInvalidNotesTooLong},
		`{"notes":"a\tb"}`:            {code: "invalid_notes", id: i18n.ErrorInvalidNotesCharacters},
		`{"expires_on":"0202-01-01"}`: {code: "invalid_expiry", id: i18n.ErrorInvalidExpiry},
	} {
		e := requireRefusal(t, api.do(t, http.MethodPatch, itemPath(item.Id), name), http.StatusUnprocessableEntity, tc.code)
		assert.Equal(t, i18n.Render(i18n.French, tc.id, nil), e.Message)
		full := strings.Replace(name, "{", `{"place_id":"`+home.String()+`",`, 1)
		if !strings.Contains(name, `"name"`) {
			full = strings.Replace(full, "{", `{"name":"x",`, 1)
		}
		requireRefusal(t, api.do(t, http.MethodPost, itemsPath, full), http.StatusUnprocessableEntity, tc.code)
	}

	missing := uuid.New()
	requireRefusal(t, api.do(t, http.MethodPost, itemsPath, itemBody(missing, "x", "")), http.StatusUnprocessableEntity, "place_not_found")
	requireRefusal(t, api.moveItem(t, item.Id, missing), http.StatusUnprocessableEntity, "place_not_found")
	requireRefusal(t, api.do(t, http.MethodGet, "/api/v1/places/"+missing.String()+"/items", ""), http.StatusNotFound, "place_not_found")
	requireRefusal(t, api.moveItem(t, missing, home), http.StatusNotFound, "item_not_found")
	requireRefusal(t, api.count(t, missing, 1), http.StatusNotFound, "item_not_found")
	requireRefusal(t, api.do(t, http.MethodPatch, itemPath(missing), `{"name":"x"}`), http.StatusNotFound, "item_not_found")

	assert.Equal(t, 4, *decodeAs[gen.Item](t, api.count(t, item.Id, -1), http.StatusOK).Quantity)
	for _, delta := range []int{-5, 9996} {
		e := requireRefusal(t, api.count(t, item.Id, delta), http.StatusConflict, "quantity_out_of_range")
		assert.Equal(t, i18n.Render(i18n.French, i18n.ErrorQuantityOutOfRange, nil), e.Message)
	}
	requireRefusal(t, api.count(t, item.Id, 0), http.StatusUnprocessableEntity, "invalid_quantity_change")
	requireRefusal(t, api.count(t, item.Id, 10000), http.StatusBadRequest, "invalid_request")
	requireRefusal(t, api.count(t, other.Id, 1), http.StatusConflict, "no_quantity")
	assert.Equal(t, 9999, *decodeAs[gen.Item](t, api.count(t, item.Id, 9995), http.StatusOK).Quantity)
	assert.Equal(t, 0, *decodeAs[gen.Item](t, api.count(t, item.Id, -9999), http.StatusOK).Quantity)

	requireRefusal(t, api.search(t, ""), http.StatusBadRequest, "invalid_request")
	requireRefusal(t, api.search(t, strings.Repeat("é", 121)), http.StatusBadRequest, "invalid_request")
	requireRefusal(t, api.do(t, http.MethodGet, "/api/v1/search", ""), http.StatusBadRequest, "invalid_request")
	assert.JSONEq(t, `{"results":[],"more":false}`, api.search(t, "?! ").Body.String())
	assert.NotContains(t, s.logs.Text(), "Perceuse")
}

func TestItemsNeedASignedInMember(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	id := uuid.New()
	for _, tc := range []struct{ method, target, body string }{
		{http.MethodGet, "/api/v1/places/" + id.String() + "/items", ""},
		{http.MethodPost, itemsPath, itemBody(id, "x", "")},
		{http.MethodGet, itemPath(id), ""},
		{http.MethodPatch, itemPath(id), `{"name":"x"}`},
		{http.MethodDelete, itemPath(id), ""},
		{http.MethodPut, itemPath(id) + "/place", `{"place_id":"` + id.String() + `"}`},
		{http.MethodPost, itemPath(id) + "/quantity-changes", `{"delta":1}`},
		{http.MethodGet, "/api/v1/search?q=x", ""},
	} {
		requireRefusal(t, s.call(t, tc.method, tc.target, tc.body), http.StatusUnauthorized, "not_signed_in")
	}
}

func TestOneHouseholdCannotReachAnothersItemsThroughTheAPI(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	ada := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	bea := placesAPI{s, s.createHousehold(t, "bea@example.com", "en")}
	kitchen := ada.create(t, "Kitchen")
	drill := ada.addItem(t, kitchen.Id, "Drill", `,"quantity":1`)
	mine := bea.addItem(t, bea.home(t), "Tent", "")

	// The answers are those for something that does not exist.
	missing := uuid.New()
	for _, call := range []func(item uuid.UUID) *httptest.ResponseRecorder{
		func(item uuid.UUID) *httptest.ResponseRecorder {
			return bea.do(t, http.MethodGet, itemPath(item), "")
		},
		func(item uuid.UUID) *httptest.ResponseRecorder {
			return bea.do(t, http.MethodPatch, itemPath(item), `{"name":"Mine"}`)
		},
		func(item uuid.UUID) *httptest.ResponseRecorder {
			return bea.do(t, http.MethodDelete, itemPath(item), "")
		},
		func(item uuid.UUID) *httptest.ResponseRecorder { return bea.count(t, item, 1) },
		func(item uuid.UUID) *httptest.ResponseRecorder { return bea.moveItem(t, item, mine.PlaceId) },
	} {
		assert.Equal(t, requireRefusal(t, call(missing), http.StatusNotFound, "item_not_found"),
			requireRefusal(t, call(drill.Id), http.StatusNotFound, "item_not_found"))
	}
	requireRefusal(t, bea.do(t, http.MethodGet, "/api/v1/places/"+kitchen.Id.String()+"/items", ""), http.StatusNotFound, "place_not_found")
	requireRefusal(t, bea.do(t, http.MethodPost, itemsPath, itemBody(kitchen.Id, "x", "")), http.StatusUnprocessableEntity, "place_not_found")
	requireRefusal(t, bea.moveItem(t, mine.Id, kitchen.Id), http.StatusUnprocessableEntity, "place_not_found")
	assert.Empty(t, bea.found(t, "drill"))
	assert.Empty(t, bea.found(t, "kitchen"))

	assert.Equal(t, drill, decodeAs[gen.Item](t, ada.do(t, http.MethodGet, itemPath(drill.Id), ""), http.StatusOK), "untouched")
	assert.Equal(t, []string{"Drill"}, ada.itemsIn(t, kitchen.Id))
}

func TestSearchFindsItemsAndPlacesWithTheirPath(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	garage := api.create(t, "Garage")
	stable := api.create(t, "Écurie")
	shelf := api.add(t, garage.Id, "Drill shelf")
	drill := api.addItem(t, shelf.Id, "Drill", "")
	api.addItem(t, home, "Tent", `,"notes":"next to the drill"`)

	assert.Equal(t, []string{"item Home > Garage > Drill shelf : Drill", "place Home > Garage > Drill shelf : Drill shelf"}, api.found(t, "drill"))
	assert.Equal(t, []string{"place Home > Écurie : Écurie"}, api.found(t, "ecurie"))
	assert.Equal(t, []string{"place Home : Home"}, api.found(t, "HOME"))
	for _, misspelt := range []string{"drxll", "drll", "drilll", "dirll"} {
		assert.Contains(t, api.found(t, misspelt), "item Home > Garage > Drill shelf : Drill", misspelt)
	}
	assert.Empty(t, api.found(t, "drxxl"))
	first := decodeAs[gen.SearchResults](t, api.search(t, "drill"), http.StatusOK).Results[0]
	assert.Equal(t, drill.Id, first.Id)
	assert.Equal(t, shelf.Id, first.Path[2].Id, "the last place of the path is the one to open")

	// The path follows the places.
	require.Equal(t, http.StatusOK, api.move(t, shelf.Id, stable.Id).Code)
	assert.Contains(t, api.found(t, "drill"), "item Home > Écurie > Drill shelf : Drill")
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, "/api/v1/places/"+shelf.Id.String(), "").Code)
	assert.Equal(t, []string{"item Home > Écurie : Drill"}, api.found(t, "drill"), "the deleted place is not found, its item moved up")
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPath(drill.Id), "").Code)
	assert.Empty(t, api.found(t, "drill"))

	for i := range service.MaxSearchResults {
		api.addItem(t, home, fmt.Sprintf("Candle %02d", i), "")
	}
	all := decodeAs[gen.SearchResults](t, api.search(t, "candle"), http.StatusOK)
	assert.Len(t, all.Results, 50)
	assert.False(t, all.More)
	assert.Equal(t, "Candle 00", all.Results[0].Name)
	assert.Equal(t, "Candle 49", all.Results[49].Name)
	api.addItem(t, home, "Candle", "")
	all = decodeAs[gen.SearchResults](t, api.search(t, "candle"), http.StatusOK)
	assert.Len(t, all.Results, 50)
	assert.True(t, all.More)
	assert.Equal(t, "Candle 48", all.Results[49].Name, "the closest are kept, whatever the order they are read in")
	assert.NotContains(t, s.logs.Text(), "candle", "what is searched for is not logged")
}

func TestTheItemLimitHoldsUnderConcurrentAdds(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	first := api.addItem(t, home, "First", "")
	_, err := s.superuser.Exec(t.Context(), `INSERT INTO items (id, household_id, place_id, name, name_key, created_at, updated_at)
		SELECT gen_random_uuid(), p.household_id, p.id, 'Item ' || n, 'item ' || n, now(), now() FROM places p, generate_series(1, 19996) AS n`)
	require.NoError(t, err)
	const tries = 12
	recs := make([]*httptest.ResponseRecorder, tries)
	var wg sync.WaitGroup
	for i := range tries {
		wg.Go(func() { recs[i] = api.do(t, http.MethodPost, itemsPath, itemBody(home, "New", "")) })
	}
	wg.Wait()
	created := 0
	for _, rec := range recs {
		if rec.Code == http.StatusCreated {
			created++
			continue
		}
		e := requireRefusal(t, rec, http.StatusConflict, "too_many_items")
		assert.Equal(t, "You've reached the limit of 20,000 items. Delete one to add another.", e.Message)
	}
	assert.Equal(t, 3, created)
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPath(first.Id), "").Code)
	api.addItem(t, home, "A deleted item does not count", "")
}

// Items added, moved and counted while the places they go to, tasks in them
// and all, are deleted: nobody waits for ever, every press accepted counts, no
// item is lost and none is in a deleted place.
func TestItemsHoldWhilePlacesAreDeleted(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.RequestTimeout = 15 * time.Second // every request waits for one lock, on a busy machine too
	s := newAppStack(t, cfg)
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	eggs := api.addItem(t, home, "Eggs", `,"quantity":0`)
	var places []gen.Place
	for i := range 4 {
		room := api.create(t, fmt.Sprintf("Room %d", i))
		places = append(places, room)
		api.addItem(t, room.Id, "Lamp", "")
		require.Equal(t, http.StatusCreated, api.do(t, http.MethodPost, "/api/v1/tasks",
			`{"title":"Sweep","schedule":{"kind":"oneOff","when":{"mode":"noDate"}},"place_id":"`+room.Id.String()+`"}`).Code)
	}
	var wg sync.WaitGroup
	var mu sync.Mutex
	accepted, strange := map[string]int{}, []string{}
	check := func(what string, rec *httptest.ResponseRecorder, allowed ...int) {
		mu.Lock()
		defer mu.Unlock()
		switch {
		case rec.Code == http.StatusServiceUnavailable: // it waited 2 seconds for its turn, on a very busy machine
		case slices.Contains(allowed, rec.Code):
			if rec.Code < 300 {
				accepted[what]++
			}
		default:
			strange = append(strange, fmt.Sprintf("%s: %d %s", what, rec.Code, rec.Body))
		}
	}
	for _, place := range places {
		wg.Go(func() {
			check("delete", api.do(t, http.MethodDelete, "/api/v1/places/"+place.Id.String(), ""), http.StatusNoContent)
		})
		for range 2 {
			wg.Go(func() {
				check("add", api.do(t, http.MethodPost, itemsPath, itemBody(place.Id, "Lamp", "")), http.StatusCreated, http.StatusUnprocessableEntity)
			})
			wg.Go(func() {
				check("move", api.moveItem(t, eggs.Id, place.Id), http.StatusOK, http.StatusUnprocessableEntity)
			})
			wg.Go(func() { check("count", api.count(t, eggs.Id, 1), http.StatusOK) })
		}
	}
	wg.Wait()
	assert.Empty(t, strange)
	for _, place := range places { // one that did not get its turn
		require.Contains(t, []int{http.StatusNoContent, http.StatusNotFound}, api.do(t, http.MethodDelete, "/api/v1/places/"+place.Id.String(), "").Code)
	}
	assert.Equal(t, accepted["count"], *decodeAs[gen.Item](t, api.do(t, http.MethodGet, itemPath(eggs.Id), ""), http.StatusOK).Quantity, "every press accepted counts")
	assert.Len(t, api.itemsIn(t, home), 1+len(places)+accepted["add"], "everything ended in Home")
	var lost int
	require.NoError(t, s.superuser.QueryRow(t.Context(), `SELECT count(*) FROM items i JOIN places p ON p.id = i.place_id WHERE p.deleted_at IS NOT NULL`).Scan(&lost))
	assert.Zero(t, lost)
}

// Changes to items and to places take from one bucket; searches have their
// own.
func TestItemChangesAndSearchesAreLimited(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.Places = config.PlacesConfig{WriteRatePerMinute: 60, WriteBurst: 3}
	s := newAppStack(t, cfg)
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	api.create(t, "Kitchen")
	item := api.addItem(t, home, "Eggs", `,"quantity":1`)
	require.Equal(t, http.StatusOK, api.count(t, item.Id, 1).Code)
	rec := api.count(t, item.Id, 1)
	requireRefusal(t, rec, http.StatusTooManyRequests, "too_many_requests")
	assert.Equal(t, "1", rec.Header().Get("Retry-After"))
	for range service.SearchBurst {
		require.Equal(t, http.StatusOK, api.search(t, "eggs").Code)
	}
	rec = api.search(t, "eggs")
	requireRefusal(t, rec, http.StatusTooManyRequests, "too_many_requests")
	assert.NotEmpty(t, rec.Header().Get("Retry-After"))
}

func TestLiveItemsChangedReachesTheHousehold(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	cookie := s.createHousehold(t, "ada@example.com", "en")
	ada := placesAPI{s.appStack, cookie}
	home := ada.home(t)
	garage := ada.create(t, "Garage")
	otherCookie, phone := s.createHousehold(t, "bea@example.com", "en"), s.signIn(t, "ada@example.com")
	bea := placesAPI{s.appStack, otherCookie}
	first, second, other := s.open(t, cookie), s.open(t, phone), s.open(t, otherCookie)
	next := func() {
		t.Helper()
		for _, l := range []*liveClient{first, second} {
			assert.JSONEq(t, `{"type":"items.changed"}`, string(l.next(t).raw))
		}
	}
	item := ada.addItem(t, home, "Eggs", `,"quantity":1`)
	next()
	require.Equal(t, http.StatusOK, ada.do(t, http.MethodPatch, itemPath(item.Id), `{"name":"Egg"}`).Code)
	next()
	require.Equal(t, http.StatusOK, ada.count(t, item.Id, 1).Code)
	next()
	require.Equal(t, http.StatusOK, ada.moveItem(t, item.Id, garage.Id).Code)
	next()
	// What changes nothing, and what is refused, says nothing: the next
	// message is the deletion's.
	require.Equal(t, http.StatusOK, ada.moveItem(t, item.Id, garage.Id).Code)
	require.Equal(t, http.StatusOK, ada.do(t, http.MethodPatch, itemPath(item.Id), `{"name":"Egg","quantity":2}`).Code)
	requireRefusal(t, ada.count(t, item.Id, -3), http.StatusConflict, "quantity_out_of_range")
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, itemPath(item.Id), "").Code)
	next()
	ada.addItem(t, garage.Id, "Rake", "")
	next()
	// One message for a deleted place, whose items moved up with it.
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, "/api/v1/places/"+garage.Id.String(), "").Code)
	for _, l := range []*liveClient{first, second} {
		assert.Equal(t, "places.changed", l.next(t).typ)
	}
	bea.create(t, "Mine")
	assert.Equal(t, "places.changed", other.next(t).typ, "the other household heard only its own")
}

// Every item tool works for an agent whose token has it; a read-only token
// has the reads alone; what the household switches off is gone.
func TestAnAgentUsesTheItemTools(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	owner := agentsAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	api := placesAPI(owner)
	home := api.home(t)
	garage := api.create(t, "Garage")
	base := s.served(t)
	session := agent(t, base, owner.create(t, `{"name":"writer","access":"read_write"}`).Secret)
	use := func(tool string, args map[string]any, into any) {
		t.Helper()
		isError, text := useTool(t, session, tool, args)
		require.False(t, isError, "%s: %s", tool, text)
		if into != nil {
			require.NoError(t, json.Unmarshal([]byte(text), into), text)
		}
	}
	var item gen.Item
	use("create_item", map[string]any{"body": map[string]any{"place_id": garage.Id, "name": "Drill", "quantity": 1}}, &item)
	id := item.Id.String()
	use("change_item_quantity", map[string]any{"itemId": id, "body": map[string]any{"delta": 2}}, &item)
	assert.Equal(t, 3, *item.Quantity)
	use("update_item", map[string]any{"itemId": id, "body": map[string]any{"notes": "New bits"}}, &item)
	use("get_item", map[string]any{"itemId": id}, &item)
	assert.Equal(t, "New bits", *item.Notes)
	var items gen.Items
	use("list_items", map[string]any{"placeId": garage.Id}, &items)
	assert.Len(t, items.Items, 1)
	assert.Nil(t, items.NextCursor)
	use("create_item", map[string]any{"body": map[string]any{"place_id": garage.Id, "name": "Saw"}}, nil)
	use("list_items", map[string]any{"placeId": garage.Id, "limit": 1}, &items)
	require.NotNil(t, items.NextCursor)
	use("list_items", map[string]any{"placeId": garage.Id, "limit": 1, "cursor": *items.NextCursor}, &items)
	require.Len(t, items.Items, 1)
	assert.Equal(t, "Saw", items.Items[0].Name)
	use("move_item", map[string]any{"itemId": id, "body": map[string]any{"place_id": home}}, &item)
	assert.Equal(t, home, item.PlaceId)
	var results gen.SearchResults
	use("search_things", map[string]any{"q": "dirll"}, &results)
	require.Len(t, results.Results, 1)
	assert.Equal(t, item.Id, results.Results[0].Id)
	assert.Equal(t, "invalid_arguments", toolCode(t, session, "search_things", map[string]any{"q": strings.Repeat("x", 121)}))

	reads := []string{"get_item", "list_items", "search_things"}
	changes := []string{"change_item_quantity", "create_item", "delete_item", "move_item", "update_item"}
	reader := agent(t, base, owner.create(t, `{"name":"reader","access":"read"}`).Secret)
	assert.Subset(t, listTools(t, reader), reads)
	for _, tool := range changes {
		assert.NotContains(t, listTools(t, reader), tool)
		assert.Equal(t, "tool_not_on_token", toolCode(t, reader, tool, map[string]any{"itemId": id, "body": map[string]any{}}))
	}
	use("delete_item", map[string]any{"itemId": id}, nil)
	assert.Equal(t, "item_not_found", toolCode(t, session, "get_item", map[string]any{"itemId": id}))

	off, err := json.Marshal(map[string]any{"switch_off": append(reads, changes...)})
	require.NoError(t, err)
	owner.changeSettings(t, string(off))
	for _, tool := range append(reads, changes...) {
		assert.NotContains(t, listTools(t, session), tool)
		assert.Equal(t, "tool_disabled", toolCode(t, session, tool, map[string]any{"itemId": id, "placeId": home, "q": "x", "body": map[string]any{}}))
	}
}
