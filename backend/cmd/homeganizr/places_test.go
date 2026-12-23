package main

import (
	"encoding/json"
	"fmt"
	"maps"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// placesAPI calls the place operations as one signed-in member.
type placesAPI struct {
	s      appStack
	cookie *http.Cookie
}

func (p placesAPI) do(t *testing.T, method, target, body string, headers ...string) *httptest.ResponseRecorder {
	t.Helper()
	return p.s.call(t, method, target, body, append([]string{"Cookie", cookieHeader(p.cookie)}, headers...)...)
}

func decodePlaces(t *testing.T, rec *httptest.ResponseRecorder) gen.Places {
	t.Helper()
	var places gen.Places
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &places), rec.Body.String())
	return places
}

func decodePlace(t *testing.T, rec *httptest.ResponseRecorder) gen.Place {
	t.Helper()
	var place gen.Place
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &place), rec.Body.String())
	return place
}

func placeNames(places gen.Places) []string {
	out := make([]string, len(places))
	for i, p := range places {
		out[i] = p.Name
	}
	return out
}

// tree reads every place, Home first.
func (p placesAPI) tree(t *testing.T) gen.Places {
	t.Helper()
	rec := p.do(t, http.MethodGet, "/api/v1/places", "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	return decodePlaces(t, rec)
}

// home is the id of the household's Home.
func (p placesAPI) home(t *testing.T) uuid.UUID {
	t.Helper()
	return homeOf(t, p.tree(t))
}

func homeOf(t *testing.T, places gen.Places) uuid.UUID {
	t.Helper()
	require.NotEmpty(t, places)
	require.Nil(t, places[0].ParentId, "Home comes first")
	return places[0].Id
}

// inside is the places directly inside parent, in their order.
func inside(places gen.Places, parent uuid.UUID) gen.Places {
	out := gen.Places{}
	for _, p := range places {
		if p.ParentId != nil && *p.ParentId == parent {
			out = append(out, p)
		}
	}
	return out
}

// rooms reads the places directly under Home.
func (p placesAPI) rooms(t *testing.T) gen.Places {
	t.Helper()
	tree := p.tree(t)
	return inside(tree, homeOf(t, tree))
}

func (p placesAPI) inside(t *testing.T, parent uuid.UUID) []string {
	t.Helper()
	return placeNames(inside(p.tree(t), parent))
}

// withParent adds the parent to the JSON object body.
func withParent(parent uuid.UUID, body string) string {
	return strings.TrimSuffix(strings.Replace(body, "{", `{"parent_id":"`+parent.String()+`",`, 1), ",")
}

func (p placesAPI) add(t *testing.T, parent uuid.UUID, name string) gen.Place {
	t.Helper()
	body, err := json.Marshal(gen.CreatePlaceRequest{ParentId: parent, Name: name})
	require.NoError(t, err)
	rec := p.do(t, http.MethodPost, "/api/v1/places", string(body))
	require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
	return decodePlace(t, rec)
}

// create adds a place directly under Home: a room.
func (p placesAPI) create(t *testing.T, name string) gen.Place {
	t.Helper()
	return p.add(t, p.home(t), name)
}

func (p placesAPI) move(t *testing.T, id, parent uuid.UUID) *httptest.ResponseRecorder {
	t.Helper()
	return p.do(t, http.MethodPut, "/api/v1/places/"+id.String()+"/parent", `{"parent_id":"`+parent.String()+`"}`)
}

func orderPath(parent uuid.UUID) string { return "/api/v1/places/" + parent.String() + "/order" }

func placeIDs(places ...gen.Place) []uuid.UUID {
	out := make([]uuid.UUID, len(places))
	for i, p := range places {
		out[i] = p.Id
	}
	return out
}

func orderBody(t *testing.T, ids []uuid.UUID) string {
	t.Helper()
	b, err := json.Marshal(map[string]any{"place_ids": ids})
	require.NoError(t, err)
	return string(b)
}

// refusal checks an error answer's status and code, and returns it.
func requireRefusal(t *testing.T, rec *httptest.ResponseRecorder, status int, code string) gen.Error {
	t.Helper()
	require.Equal(t, status, rec.Code, rec.Body.String())
	e := decodeError(t, rec)
	require.Equal(t, code, e.Code)
	require.NotEmpty(t, e.Message)
	return e
}

func TestPlacesFromAddingToRemoving(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)

	raw := api.do(t, http.MethodGet, "/api/v1/places", "").Body.String()
	assert.JSONEq(t, `[{"id":"`+home.String()+`","name":"Home"}]`, raw, "a new household has Home, and nothing in it")

	kitchen := api.create(t, "  Kitchen ")
	assert.Equal(t, "Kitchen", kitchen.Name, "surrounding spaces are removed")
	hall := api.create(t, "Hall")
	garage := api.create(t, "Garage")
	assert.Equal(t, []string{"Kitchen", "Hall", "Garage"}, placeNames(api.rooms(t)), "a new room goes last")

	// Rename, keeping the place; the same name in another case is allowed.
	rec := api.do(t, http.MethodPatch, "/api/v1/places/"+hall.Id.String(), `{"name":"Entrance"}`)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, gen.Place{Id: hall.Id, ParentId: &home, Name: "Entrance"}, decodePlace(t, rec))
	rec = api.do(t, http.MethodPatch, "/api/v1/places/"+kitchen.Id.String(), `{"name":"kitchen"}`)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, []string{"kitchen", "Entrance", "Garage"}, placeNames(api.rooms(t)))

	// Reorder.
	rec = api.do(t, http.MethodPut, orderPath(home), orderBody(t, placeIDs(garage, kitchen, hall)))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, []string{"Garage", "kitchen", "Entrance"}, placeNames(decodePlaces(t, rec)))
	assert.Equal(t, decodePlaces(t, rec), api.rooms(t), "the answer is the list as it is read now")

	// Remove.
	rec = api.do(t, http.MethodDelete, "/api/v1/places/"+kitchen.Id.String(), "")
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	assert.Empty(t, rec.Body.String())
	assert.Equal(t, []string{"Garage", "Entrance"}, placeNames(api.rooms(t)))
	replacement := api.create(t, "Kitchen")
	assert.NotEqual(t, kitchen.Id, replacement.Id)
	var marked bool
	require.NoError(t, s.superuser.QueryRow(t.Context(), `SELECT deleted_at IS NOT NULL AND deleted_by IS NOT NULL
		FROM places WHERE id = $1`, kitchen.Id).Scan(&marked))
	assert.True(t, marked)
	assert.Equal(t, []string{"Garage", "Entrance", "Kitchen"}, placeNames(api.rooms(t)))

	// Logged with ids, never names.
	assert.Len(t, s.logs.Find("place added"), 4)
	assert.Len(t, s.logs.Find("place renamed"), 2)
	assert.Len(t, s.logs.Find("places reordered"), 1)
	assert.Len(t, s.logs.Find("place deleted"), 1)
	assert.Equal(t, kitchen.Id.String(), s.logs.Find("place deleted")[0].Str(observability.KeyPlaceID))
	assert.NotEmpty(t, s.logs.Find("place deleted")[0].Str(observability.KeyHouseholdID))
	for _, name := range []string{"Kitchen", "Garage", "Entrance"} {
		assert.NotContains(t, s.logs.Text(), name)
	}
	assert.NotContains(t, s.scrape(t), "Kitchen")
}

func TestPlaceRefusals(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	kitchen := api.create(t, "Kitchen")
	hall := api.create(t, "Hall")
	missing := uuid.New().String()
	path := "/api/v1/places/" + hall.Id.String()

	// The contract refuses a body that does not fit it.
	for name, tc := range map[string]struct{ method, target, body string }{
		"no name":              {http.MethodPost, "/api/v1/places", withParent(home, `{}`)},
		"name not a string":    {http.MethodPost, "/api/v1/places", withParent(home, `{"name":3}`)},
		"empty name":           {http.MethodPost, "/api/v1/places", withParent(home, `{"name":""}`)},
		"far too long":         {http.MethodPost, "/api/v1/places", withParent(home, `{"name":"`) + strings.Repeat("x", 201) + `"}`},
		"unknown field":        {http.MethodPost, "/api/v1/places", withParent(home, `{"name":"x","size":1}`)},
		"no parent":            {http.MethodPost, "/api/v1/places", `{"name":"x"}`},
		"move without parent":  {http.MethodPut, path + "/parent", `{}`},
		"rename empty":         {http.MethodPatch, path, `{"name":""}`},
		"rename id not a uuid": {http.MethodPatch, "/api/v1/places/nope", `{"name":"x"}`},
		"delete id not a uuid": {http.MethodDelete, "/api/v1/places/nope", ""},
		"order not a list":     {http.MethodPut, orderPath(home), `{"place_ids":"x"}`},
		"order with repeats":   {http.MethodPut, orderPath(home), orderBody(t, []uuid.UUID{kitchen.Id, kitchen.Id})},
		"order without ids":    {http.MethodPut, orderPath(home), `{}`},
		"order bad id":         {http.MethodPut, orderPath(home), `{"place_ids":["x"]}`},
	} {
		t.Run(name, func(t *testing.T) {
			requireRefusal(t, api.do(t, tc.method, tc.target, tc.body), http.StatusBadRequest, "invalid_request")
		})
	}

	// A name the contract accepts but that is not a name.
	for name, body := range map[string]string{
		"only spaces":     `{"name":"   "}`,
		"control":         `{"name":"Kit\nchen"}`,
		"only zero-width": `{"name":"\u200b"}`,
		"zero-width":      `{"name":"Kit\u200bchen"}`,
		"tag characters":  `{"name":"K\udb40\udc61\udb40\udc7f"}`,
		"too long":        `{"name":"` + fmt.Sprintf("%041d", 1) + `"}`,
	} {
		t.Run("create "+name, func(t *testing.T) {
			requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/places", withParent(home, body)), http.StatusUnprocessableEntity, "invalid_name")
		})
		t.Run("rename "+name, func(t *testing.T) {
			requireRefusal(t, api.do(t, http.MethodPatch, path, body), http.StatusUnprocessableEntity, "invalid_name")
		})
	}

	// Names are unique, ignoring case.
	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/places", withParent(home, `{"name":"KITCHEN"}`)), http.StatusConflict, "place_name_taken")
	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/places", withParent(home, `{"name":" kitchen "}`)), http.StatusConflict, "place_name_taken")
	requireRefusal(t, api.do(t, http.MethodPatch, path, `{"name":"kitchen"}`), http.StatusConflict, "place_name_taken")

	// Unknown rooms.
	requireRefusal(t, api.do(t, http.MethodPatch, "/api/v1/places/"+missing, `{"name":"x"}`), http.StatusNotFound, "place_not_found")
	requireRefusal(t, api.do(t, http.MethodDelete, "/api/v1/places/"+missing, ""), http.StatusNotFound, "place_not_found")

	// A reorder must be exactly the household's rooms.
	extra := uuid.New()
	for name, ids := range map[string][]uuid.UUID{
		"missing one":  {hall.Id},
		"none":         {},
		"an extra one": {hall.Id, kitchen.Id, extra},
		"a stranger":   {hall.Id, extra},
	} {
		t.Run("reorder "+name, func(t *testing.T) {
			requireRefusal(t, api.do(t, http.MethodPut, orderPath(home), orderBody(t, ids)), http.StatusConflict, "places_changed")
		})
	}
	assert.Equal(t, []string{"Kitchen", "Hall"}, placeNames(api.rooms(t)), "no refusal changed anything")

	// Every refusal is one Warn with its rule, and none holds a name.
	var rules []string
	for _, l := range s.logs.Find("request refused") {
		rules = append(rules, l.Str(observability.KeyRule))
	}
	assert.Contains(t, rules, "place_name_taken")
	assert.Contains(t, rules, "place_not_found")
	assert.Contains(t, rules, "places_changed")
	assert.Contains(t, rules, "invalid_name")
}

func TestPlacesNeedASignedInMember(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	home := uuid.New()
	id := home.String()
	for _, tc := range []struct{ method, target, body string }{
		{http.MethodGet, "/api/v1/places", ""},
		{http.MethodPost, "/api/v1/places", withParent(home, `{"name":"Kitchen"}`)},
		{http.MethodPatch, "/api/v1/places/" + id, `{"name":"Kitchen"}`},
		{http.MethodDelete, "/api/v1/places/" + id, ""},
		{http.MethodPut, orderPath(home), `{"place_ids":[]}`},
		{http.MethodPut, "/api/v1/places/" + id + "/parent", `{"parent_id":"` + id + `"}`},
	} {
		t.Run(tc.method+" "+tc.target, func(t *testing.T) {
			requireRefusal(t, s.call(t, tc.method, tc.target, tc.body), http.StatusUnauthorized, "not_signed_in")
		})
	}
	assert.Zero(t, s.rows(t, "places"))
}

// A refusal is in the member's language (their saved language, set from the
// request's when the household was created).
func TestPlaceMessagesAreTranslated(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	for lang, api := range map[string]placesAPI{
		"fr": {s, s.createHousehold(t, "ada@example.com", "fr")},
		"es": {s, s.createHousehold(t, "bea@example.com", "es")},
	} {
		tag := i18n.French
		if lang == "es" {
			tag = i18n.Spanish
		}
		home := api.home(t)
		room := api.create(t, "Cuisine")
		for _, tc := range []struct {
			id     i18n.MessageID
			do     func() *httptest.ResponseRecorder
			code   string
			status int
		}{
			{i18n.ErrorPlaceNameTaken, func() *httptest.ResponseRecorder {
				return api.do(t, http.MethodPost, "/api/v1/places", withParent(home, `{"name":"cuisine"}`))
			}, "place_name_taken", http.StatusConflict},
			{i18n.ErrorPlaceNotFound, func() *httptest.ResponseRecorder {
				return api.do(t, http.MethodDelete, "/api/v1/places/"+uuid.New().String(), "")
			}, "place_not_found", http.StatusNotFound},
			{i18n.ErrorPlacesChanged, func() *httptest.ResponseRecorder {
				return api.do(t, http.MethodPut, orderPath(home), orderBody(t, []uuid.UUID{}))
			}, "places_changed", http.StatusConflict},
			{i18n.ErrorInvalidPlaceNameBlank, func() *httptest.ResponseRecorder {
				return api.do(t, http.MethodPatch, "/api/v1/places/"+room.Id.String(), `{"name":" "}`)
			}, "invalid_name", http.StatusUnprocessableEntity},
			{i18n.ErrorInvalidPlaceNameCharacters, func() *httptest.ResponseRecorder {
				return api.do(t, http.MethodPatch, "/api/v1/places/"+room.Id.String(), `{"name":"a\nb"}`)
			}, "invalid_name", http.StatusUnprocessableEntity},
		} {
			e := requireRefusal(t, tc.do(), tc.status, tc.code)
			assert.Equal(t, i18n.Render(tag, tc.id, nil), e.Message, lang+" "+tc.code)
			assert.NotEqual(t, i18n.Render(i18n.English, tc.id, nil), e.Message, lang+" "+tc.code)
		}
	}
}

// The limit and the order hold when members act at the same moment.
func TestThePlaceLimitHoldsUnderConcurrentAdds(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.RequestTimeout = 15 * time.Second // every request waits for one lock, on a busy machine too
	s := newAppStack(t, cfg)
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	me := decodeMe(t, api.do(t, http.MethodGet, "/api/v1/me", ""))
	_, err := s.superuser.Exec(t.Context(), `INSERT INTO places (id, household_id, parent_id, name, name_key, position)
		SELECT gen_random_uuid(), $1, $2, 'Room ' || n, 'room ' || n, n FROM generate_series(0, 1993) AS n`, me.Household.Id, home)
	require.NoError(t, err)

	const tries = 24
	codes := make([]int, tries)
	var wg sync.WaitGroup
	for i := range tries {
		wg.Go(func() {
			rec := api.doInTurn(t, http.MethodPost, "/api/v1/places", withParent(home, fmt.Sprintf(`{"name":"New %d"}`, i)))
			codes[i] = rec.Code
			if rec.Code == http.StatusConflict {
				var e gen.Error
				if json.Unmarshal(rec.Body.Bytes(), &e) != nil || e.Code != "too_many_places" {
					codes[i] = -1
				}
			}
		})
	}
	wg.Wait()
	created, refused := 0, 0
	for _, c := range codes {
		switch c {
		case http.StatusCreated:
			created++
		case http.StatusConflict:
			refused++
		default:
			t.Errorf("unexpected answer %d", c)
		}
	}
	assert.Equal(t, 5, created, "exactly what was left")
	assert.Equal(t, tries-5, refused, "the others were refused for the limit")
	assert.Len(t, api.tree(t), 2000, "Home counts")
	assert.Equal(t, 2000, s.rows(t, "places"))
	requireDistinctPlaces(t, s, me.Household.Id)
}

// Adds, removals, reorders and renames at once: no lost room, no two rooms
// in one place, and each reorder either takes effect whole or is refused.
func TestPlaceOrderHoldsUnderConcurrentChanges(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.RequestTimeout = 15 * time.Second // every request waits for one lock, on a busy machine too
	s := newAppStack(t, cfg)
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	me := decodeMe(t, api.do(t, http.MethodGet, "/api/v1/me", ""))

	var seeded []gen.Place
	for i := range 10 {
		seeded = append(seeded, api.create(t, fmt.Sprintf("Seed %d", i)))
	}

	var (
		wg      sync.WaitGroup
		mu      sync.Mutex
		added   []string
		removed []uuid.UUID
		failed  []string
	)
	record := func(format string, args ...any) {
		mu.Lock()
		defer mu.Unlock()
		failed = append(failed, fmt.Sprintf(format, args...))
	}
	for i := range 16 {
		wg.Go(func() {
			name := fmt.Sprintf("Added %d", i)
			rec := api.doInTurn(t, http.MethodPost, "/api/v1/places", withParent(home, fmt.Sprintf(`{"name":%q}`, name)))
			if rec.Code != http.StatusCreated {
				record("add %d: %d %s", i, rec.Code, rec.Body.String())
				return
			}
			mu.Lock()
			added = append(added, name)
			mu.Unlock()
		})
	}
	for i := range 4 {
		wg.Go(func() {
			rec := api.doInTurn(t, http.MethodDelete, "/api/v1/places/"+seeded[i].Id.String(), "")
			if rec.Code != http.StatusNoContent {
				record("remove %d: %d", i, rec.Code)
				return
			}
			mu.Lock()
			removed = append(removed, seeded[i].Id)
			mu.Unlock()
		})
	}
	for i := 4; i < 8; i++ {
		wg.Go(func() {
			rec := api.doInTurn(t, http.MethodPatch, "/api/v1/places/"+seeded[i].Id.String(), fmt.Sprintf(`{"name":"Renamed %d"}`, i))
			if rec.Code != http.StatusOK {
				record("rename %d: %d", i, rec.Code)
			}
		})
	}
	for range 8 {
		wg.Go(func() {
			// Each tries the order it read, reversed: refused when the set
			// changed in between, never half done.
			rec := api.do(t, http.MethodGet, "/api/v1/places", "")
			list := inside(decodePlaces(t, rec), home)
			ids := placeIDs(list...)
			for l, r := 0, len(ids)-1; l < r; l, r = l+1, r-1 {
				ids[l], ids[r] = ids[r], ids[l]
			}
			rec = api.doInTurn(t, http.MethodPut, orderPath(home), orderBody(t, ids))
			switch rec.Code {
			case http.StatusOK:
			case http.StatusConflict:
				var e gen.Error
				if json.Unmarshal(rec.Body.Bytes(), &e) != nil || e.Code != "places_changed" {
					record("reorder refused with %s", rec.Body.String())
				}
			default:
				record("reorder: %d %s", rec.Code, rec.Body.String())
			}
		})
	}
	wg.Wait()
	assert.Empty(t, failed)

	got := api.rooms(t)
	assert.Len(t, got, 10-4+16, "every added room is there, every removed one is gone")
	have := map[uuid.UUID]bool{}
	for _, r := range got {
		have[r.Id] = true
	}
	for _, id := range removed {
		assert.False(t, have[id])
	}
	names := placeNames(got)
	for _, n := range added {
		assert.Contains(t, names, n, "no added room was lost")
	}
	requireDistinctPlaces(t, s, me.Household.Id)

	// The stored order is the order read, and a reorder of exactly that list
	// still works.
	rec := api.do(t, http.MethodPut, orderPath(home), orderBody(t, placeIDs(got...)))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, got, decodePlaces(t, rec))
}

// doInTurn is do, sent again while the household's lock is taken for longer
// than a request waits for it (503): on a busy machine, many changes at once
// do not all get their turn the first time.
func (p placesAPI) doInTurn(t *testing.T, method, target, body string) *httptest.ResponseRecorder {
	t.Helper()
	for range 10 {
		if rec := p.do(t, method, target, body); rec.Code != http.StatusServiceUnavailable {
			return rec
		}
	}
	return p.do(t, method, target, body)
}

func requireDistinctPlaces(t *testing.T, s appStack, household uuid.UUID) {
	t.Helper()
	rows, err := s.superuser.Query(t.Context(), `SELECT position FROM places WHERE household_id = $1 AND parent_id IS NOT NULL AND deleted_at IS NULL ORDER BY position`, household)
	require.NoError(t, err)
	positions, err := pgx.CollectRows(rows, pgx.RowTo[int])
	require.NoError(t, err)
	for i := 1; i < len(positions); i++ {
		require.Greater(t, positions[i], positions[i-1], "two rooms share a place")
	}
}

func TestOneHouseholdCannotChangeAnothersPlaces(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	ada := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	bea := placesAPI{s, s.createHousehold(t, "bea@example.com", "en")}
	kitchen := ada.create(t, "Kitchen")
	hall := ada.create(t, "Hall")
	home := bea.home(t)
	mine := bea.create(t, "Kitchen") // the same name in another household is fine

	assert.Equal(t, []string{"Kitchen"}, placeNames(bea.rooms(t)))
	assert.Equal(t, []string{"Kitchen", "Hall"}, placeNames(ada.rooms(t)))

	// bea cannot tell another household's room from one that does not exist.
	unknown := requireRefusal(t, bea.do(t, http.MethodDelete, "/api/v1/places/"+uuid.New().String(), ""), http.StatusNotFound, "place_not_found")
	foreign := requireRefusal(t, bea.do(t, http.MethodDelete, "/api/v1/places/"+hall.Id.String(), ""), http.StatusNotFound, "place_not_found")
	assert.Equal(t, unknown, foreign)
	renamed := requireRefusal(t, bea.do(t, http.MethodPatch, "/api/v1/places/"+hall.Id.String(), `{"name":"Mine now"}`), http.StatusNotFound, "place_not_found")
	assert.Equal(t, unknown, renamed)
	// Neither can she use one as a parent, nor order inside it.
	noParent := requireRefusal(t, bea.move(t, mine.Id, uuid.New()), http.StatusUnprocessableEntity, "parent_not_found")
	assert.Equal(t, noParent, requireRefusal(t, bea.move(t, mine.Id, hall.Id), http.StatusUnprocessableEntity, "parent_not_found"))
	assert.Equal(t, noParent, requireRefusal(t, bea.do(t, http.MethodPost, "/api/v1/places", withParent(hall.Id, `{"name":"Mine"}`)), http.StatusUnprocessableEntity, "parent_not_found"))
	assert.Equal(t, unknown, requireRefusal(t, bea.move(t, hall.Id, mine.Id), http.StatusNotFound, "place_not_found"))
	assert.Equal(t, unknown, requireRefusal(t, bea.do(t, http.MethodPut, orderPath(ada.home(t)), orderBody(t, []uuid.UUID{hall.Id, kitchen.Id})), http.StatusNotFound, "place_not_found"))
	// Neither can she order them, even together with her own.
	requireRefusal(t, bea.do(t, http.MethodPut, orderPath(home), orderBody(t, []uuid.UUID{hall.Id, kitchen.Id, mine.Id})), http.StatusConflict, "places_changed")
	requireRefusal(t, bea.do(t, http.MethodPut, orderPath(home), orderBody(t, []uuid.UUID{hall.Id, kitchen.Id})), http.StatusConflict, "places_changed")

	assert.Equal(t, []string{"Kitchen", "Hall"}, placeNames(ada.rooms(t)), "ada's rooms are untouched")
	assert.Equal(t, []string{"Kitchen"}, placeNames(bea.rooms(t)))
	assert.Equal(t, 5, s.rows(t, "places"), "two Homes and three rooms")
}

// Every change reaches every connection of the household, the one that made
// it included, as a bare signal; the list a browser then reads is the
// current one; another household hears nothing.
func TestLivePlacesChangedReachesTheHousehold(t *testing.T) {
	t.Parallel()
	s := newLiveStack(t, liveConfig())
	adaCookie := s.createHousehold(t, "ada@example.com", "en")
	ada := placesAPI{s.appStack, adaCookie}
	home := ada.home(t)
	phone := s.signIn(t, "ada@example.com")
	beaCookie := s.createHousehold(t, "bea@example.com", "en")
	bea := placesAPI{s.appStack, beaCookie}

	first, second, other := s.open(t, adaCookie), s.open(t, phone), s.open(t, beaCookie)
	next := func(l *liveClient, want ...string) {
		t.Helper()
		m := l.next(t)
		require.Equal(t, "places.changed", m.typ)
		assert.JSONEq(t, `{"type":"places.changed"}`, string(m.raw), "a signal with no list")
		assert.Equal(t, want, placeNames(ada.rooms(t)), "what is read after it is the current list")
	}

	ada.create(t, "Kitchen")
	next(first, "Kitchen")
	next(second, "Kitchen")
	hall := ada.create(t, "Hall")
	next(first, "Kitchen", "Hall")
	next(second, "Kitchen", "Hall")

	rec := ada.do(t, http.MethodPatch, "/api/v1/places/"+hall.Id.String(), `{"name":"Entrance"}`)
	require.Equal(t, http.StatusOK, rec.Code)
	next(first, "Kitchen", "Entrance")
	next(second, "Kitchen", "Entrance")

	kitchen := ada.rooms(t)[0]
	require.Equal(t, http.StatusOK, ada.do(t, http.MethodPut, orderPath(home), orderBody(t, placeIDs(hall, kitchen))).Code)
	next(first, "Entrance", "Kitchen")
	next(second, "Entrance", "Kitchen")

	// A move, then the same move again, which changes nothing and says
	// nothing.
	require.Equal(t, http.StatusOK, ada.move(t, kitchen.Id, hall.Id).Code)
	next(first, "Entrance")
	next(second, "Entrance")
	require.Equal(t, http.StatusOK, ada.move(t, kitchen.Id, hall.Id).Code)

	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodDelete, "/api/v1/places/"+hall.Id.String(), "").Code)
	next(first, "Kitchen")
	next(second, "Kitchen")

	// A refused change publishes nothing: the next message either connection
	// reads is the next real one.
	requireRefusal(t, ada.do(t, http.MethodPost, "/api/v1/places", withParent(home, `{"name":"kitchen"}`)), http.StatusConflict, "place_name_taken")
	ada.create(t, "Attic")
	next(first, "Kitchen", "Attic")
	next(second, "Kitchen", "Attic")

	// The other household's first message is its own.
	bea.create(t, "Mine")
	next2 := other.next(t)
	require.Equal(t, "places.changed", next2.typ)
	assert.JSONEq(t, `{"type":"places.changed"}`, string(next2.raw))

	published := s.logs.Find("live event published")
	require.NotEmpty(t, published)
	last := published[len(published)-2]
	assert.Equal(t, "household", last.Str("audience"))
	assert.NotContains(t, s.logs.Text(), "Kitchen")
	assert.Contains(t, s.scrape(t), `homeganizr_live_events_delivered_total{type="places.changed"}`)
}

// Names with accents, in any form, and names with invisible characters, as a
// member would type or paste them, against the real database.
func TestPlaceNamesWithAccentsAndInvisibleCharacters(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	post := func(name string) *httptest.ResponseRecorder {
		body, err := json.Marshal(map[string]string{"name": name})
		require.NoError(t, err)
		return api.do(t, http.MethodPost, "/api/v1/places", withParent(home, string(body)))
	}

	ecurie := api.create(t, "Écurie")
	requireRefusal(t, post("écurie"), http.StatusConflict, "place_name_taken")
	requireRefusal(t, post("ÉCURIE"), http.StatusConflict, "place_name_taken")
	requireRefusal(t, post("E\u0301curie"), http.StatusConflict, "place_name_taken")

	// The name is stored in its composed form, as typed otherwise.
	decomposed := api.create(t, "Cafe\u0301")
	assert.Equal(t, "Café", decomposed.Name)
	api.create(t, "STRASSE")
	requireRefusal(t, post("straße"), http.StatusConflict, "place_name_taken")

	// The room that has the name may change its case or form.
	rec := api.do(t, http.MethodPatch, "/api/v1/places/"+ecurie.Id.String(), `{"name":"écurie"}`)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, "écurie", decodePlace(t, rec).Name)
	rec = api.do(t, http.MethodPatch, "/api/v1/places/"+ecurie.Id.String(), `{"name":"E\u0301CURIE"}`)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, "ÉCURIE", decodePlace(t, rec).Name)
	rec = api.do(t, http.MethodPatch, "/api/v1/places/"+decomposed.Id.String(), `{"name":"ecurie"}`)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())

	// Invisible characters are refused, joiners that emoji need are not.
	for _, name := range []string{"Kit\u200bchen", "Kit\u00adchen", "Kit\u2060chen", "K\U000e0061\U000e007f", "Kit\u2028chen"} {
		requireRefusal(t, post(name), http.StatusUnprocessableEntity, "invalid_name")
		raw, err := json.Marshal(map[string]string{"name": name})
		require.NoError(t, err)
		rec := api.do(t, http.MethodPatch, "/api/v1/places/"+ecurie.Id.String(), string(raw))
		requireRefusal(t, rec, http.StatusUnprocessableEntity, "invalid_name")
	}
	assert.Equal(t, "🛁\u200d🛁", api.create(t, "🛁\u200d🛁").Name)

	// A name of 40 characters passes whatever surrounds it; 41 is refused with
	// its own message, not the one for a blank name.
	forty := strings.Repeat("é", 40)
	assert.Equal(t, forty, api.create(t, "  "+forty+"  ").Name)
	long := requireRefusal(t, post(forty+"x"), http.StatusUnprocessableEntity, "invalid_name")
	assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorInvalidPlaceNameTooLong, nil), long.Message)
	blank := requireRefusal(t, post("   "), http.StatusUnprocessableEntity, "invalid_name")
	assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorInvalidPlaceNameBlank, nil), blank.Message)
	assert.NotEqual(t, long.Message, blank.Message)
}

// A member who changes rooms too fast is told to wait; reading is free.
func TestPlaceWritesAreLimitedPerMember(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.Places = config.PlacesConfig{WriteRatePerMinute: 60, WriteBurst: 2}
	s := newAppStack(t, cfg)
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	kitchen := api.create(t, "Kitchen")
	api.create(t, "Hall")

	body := orderBody(t, []uuid.UUID{kitchen.Id})
	for _, tc := range []struct{ method, target, body string }{
		{http.MethodPost, "/api/v1/places", withParent(home, `{"name":"Garage"}`)},
		{http.MethodPatch, "/api/v1/places/" + kitchen.Id.String(), `{"name":"Kitchen 2"}`},
		{http.MethodDelete, "/api/v1/places/" + kitchen.Id.String(), ""},
		{http.MethodPut, orderPath(home), body},
		{http.MethodPut, "/api/v1/places/" + kitchen.Id.String() + "/parent", `{"parent_id":"` + home.String() + `"}`},
	} {
		rec := api.do(t, tc.method, tc.target, tc.body)
		requireRefusal(t, rec, http.StatusTooManyRequests, "too_many_requests")
		assert.Equal(t, "1", rec.Header().Get("Retry-After"), tc.method)
	}
	assert.Equal(t, []string{"Kitchen", "Hall"}, placeNames(api.rooms(t)), "limited requests changed nothing, and reading is not limited")

	other := placesAPI{s, s.createHousehold(t, "bea@example.com", "en")}
	other.create(t, "Kitchen")

	// A minute later the bucket has refilled.
	s.clock.Advance(time.Minute)
	api.create(t, "Garage")
}

// The session cookie is not read on a cross-site request that changes
// something, so it is answered as not signed in, and nothing changes.
func TestPlaceChangesIgnoreTheCookieOnCrossSiteRequests(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	kitchen := api.create(t, "Kitchen")
	for _, tc := range []struct{ method, target, body string }{
		{http.MethodPost, "/api/v1/places", withParent(home, `{"name":"Garage"}`)},
		{http.MethodPatch, "/api/v1/places/" + kitchen.Id.String(), `{"name":"Kitchen 2"}`},
		{http.MethodDelete, "/api/v1/places/" + kitchen.Id.String(), ""},
		{http.MethodPut, orderPath(home), orderBody(t, []uuid.UUID{kitchen.Id})},
		{http.MethodPut, "/api/v1/places/" + kitchen.Id.String() + "/parent", `{"parent_id":"` + home.String() + `"}`},
	} {
		requireRefusal(t, api.do(t, tc.method, tc.target, tc.body, "Sec-Fetch-Site", "cross-site"), http.StatusUnauthorized, "not_signed_in")
		requireRefusal(t, api.do(t, tc.method, tc.target, tc.body, "Origin", "https://evil.example"), http.StatusUnauthorized, "not_signed_in")
	}
	assert.Equal(t, []string{"Kitchen"}, placeNames(api.rooms(t)))
}

// The whole life of a tree, with a task on a shelf: adding inside places,
// moving with what is inside, ordering one level, deleting a middle place.
func TestATreeOfPlacesAndItsTasks(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	garage, kitchen := api.create(t, "Garage"), api.create(t, "Kitchen")
	cabinet := api.add(t, garage.Id, "Cabinet")
	assert.Equal(t, &garage.Id, cabinet.ParentId)
	shelf := api.add(t, cabinet.Id, "Shelf 1")
	api.add(t, cabinet.Id, "Shelf 2")
	api.add(t, garage.Id, "Bench")

	tasks := tasksAPI{s, api.cookie}
	task := tasks.create(t, taskBody(t, "Oil the drill", "noDate", "", map[string]any{"place_id": shelf.Id}))
	room := func() string {
		row := tasks.now(t).AnyTime[0]
		if row.Room == nil {
			return ""
		}
		return row.Room.Name
	}
	assert.Equal(t, "Garage", room(), "the room its place is in")

	// The cabinet goes to the kitchen, with its shelves and their task.
	rec := api.move(t, cabinet.Id, kitchen.Id)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, gen.Place{Id: cabinet.Id, ParentId: &kitchen.Id, Name: "Cabinet"}, decodePlace(t, rec))
	assert.Equal(t, []string{"Bench"}, api.inside(t, garage.Id))
	assert.Equal(t, []string{"Shelf 1", "Shelf 2"}, api.inside(t, cabinet.Id))
	assert.Equal(t, "Kitchen", room())
	rec = tasks.do(t, http.MethodPut, "/api/v1/tasks/"+task.ID, taskBody(t, "Oil it", "noDate", "", nil))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Contains(t, rec.Body.String(), `"place_id":"`+shelf.Id.String()+`"`)
	assert.Contains(t, rec.Body.String(), `"room_id":"`+kitchen.Id.String()+`"`)

	// Refused moves.
	requireRefusal(t, api.move(t, kitchen.Id, shelf.Id), http.StatusConflict, "place_inside_itself")
	requireRefusal(t, api.move(t, home, shelf.Id), http.StatusConflict, "home_is_fixed")
	requireRefusal(t, api.do(t, http.MethodDelete, "/api/v1/places/"+home.String(), ""), http.StatusConflict, "home_is_fixed")
	api.add(t, garage.Id, "cabinet")
	requireRefusal(t, api.move(t, cabinet.Id, garage.Id), http.StatusConflict, "place_name_taken")

	// Order inside one place only.
	list := inside(api.tree(t), cabinet.Id)
	rec = api.do(t, http.MethodPut, orderPath(cabinet.Id), orderBody(t, placeIDs(list[1], list[0])))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, []string{"Shelf 2", "Shelf 1"}, placeNames(decodePlaces(t, rec)))
	requireRefusal(t, api.do(t, http.MethodPut, orderPath(cabinet.Id), orderBody(t, placeIDs(garage, kitchen))), http.StatusConflict, "places_changed")

	// Deleting the shelf leaves its task in the cabinet; deleting the
	// kitchen makes the cabinet a room; deleting that empties the task.
	remove := func(id uuid.UUID) *httptest.ResponseRecorder {
		return api.do(t, http.MethodDelete, "/api/v1/places/"+id.String(), "")
	}
	require.Equal(t, http.StatusNoContent, remove(shelf.Id).Code)
	assert.Equal(t, "Kitchen", room())
	row := tasks.now(t).AnyTime[0]
	require.NotNil(t, row.Place)
	assert.Equal(t, cabinet.Id.String(), row.Place.ID, "up one level")
	api.add(t, home, "Cabinet")
	requireRefusal(t, remove(kitchen.Id), http.StatusConflict, "moved_up_name_taken")
	assert.Equal(t, []string{"Garage", "Kitchen", "Cabinet"}, placeNames(api.rooms(t)), "nothing moved")
	require.Equal(t, http.StatusOK, api.do(t, http.MethodPatch, "/api/v1/places/"+cabinet.Id.String(), `{"name":"Dresser"}`).Code)
	require.Equal(t, http.StatusNoContent, remove(kitchen.Id).Code)
	assert.Equal(t, []string{"Garage", "Dresser", "Cabinet"}, placeNames(api.rooms(t)), "in its spot")
	assert.Equal(t, "Dresser", room())
	require.Equal(t, http.StatusNoContent, remove(cabinet.Id).Code)
	assert.Empty(t, room())

	// Home can have another name.
	require.Equal(t, http.StatusOK, api.do(t, http.MethodPatch, "/api/v1/places/"+home.String(), `{"name":"The cabin"}`).Code)
	assert.Equal(t, "The cabin", api.tree(t)[0].Name)
}

// A task is at any place except Home, exactly; rows carry it with its room.
func TestATaskAtAnyPlace(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	tasks := tasksAPI{s, api.cookie}
	garage := api.create(t, "Garage")
	cabinet := api.add(t, garage.Id, "Cabinet")
	shelf := api.add(t, cabinet.Id, "Shelf")
	box := api.add(t, shelf.Id, "Box")
	gone := api.add(t, garage.Id, "Gone")
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, "/api/v1/places/"+gone.Id.String(), "").Code)
	other := placesAPI{s, s.createHousehold(t, "bea@example.com", "en")}
	theirs := other.add(t, other.create(t, "Attic").Id, "Trunk")

	at := func(id uuid.UUID) map[string]any { return map[string]any{"place_id": id} }
	requirePlace := func(task taskView, place uuid.UUID) {
		t.Helper()
		require.NotNil(t, task.PlaceID)
		require.NotNil(t, task.RoomID)
		assert.Equal(t, place.String(), *task.PlaceID)
		assert.Equal(t, garage.Id.String(), *task.RoomID)
	}
	weekly := func(title string, place uuid.UUID) string {
		return `{"title":"` + title + `","place_id":"` + place.String() +
			`","schedule":{"kind":"afterCompletion","every":1,"unit":"weeks","firstDue":"2026-12-12"}}`
	}
	save := func(id, body string) taskView {
		t.Helper()
		rec := tasks.do(t, http.MethodPut, "/api/v1/tasks/"+id, body)
		require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
		var task taskView
		require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &task))
		return task
	}

	task := tasks.create(t, taskBody(t, "Oil the drill", "noDate", "", at(box.Id)))
	requirePlace(task, box.Id)
	requirePlace(save(task.ID, taskBody(t, "Oil it", "noDate", "", at(shelf.Id))), shelf.Id)
	requirePlace(save(task.ID, taskBody(t, "Oil it", "noDate", "", at(box.Id))), box.Id)
	requirePlace(save(task.ID, taskBody(t, "Oil it", "noDate", "", nil)), box.Id)

	// Every list carries the place and its room.
	row := tasks.now(t).AnyTime[0]
	require.NotNil(t, row.Place)
	require.NotNil(t, row.Room)
	assert.Equal(t, []string{box.Id.String(), "Box", "Garage"}, []string{row.Place.ID, row.Place.Name, row.Room.Name})
	weeklyTask := tasks.create(t, weekly("Sweep", cabinet.Id))
	paused := tasks.create(t, weekly("Water", shelf.Id))
	require.Equal(t, http.StatusOK, tasks.do(t, http.MethodPost, "/api/v1/tasks/"+paused.ID+"/pause", "").Code)
	want := func(place gen.Place) string {
		return `"place":{"id":"` + place.Id.String() + `","name":"` + place.Name + `"}`
	}
	list := tasks.do(t, http.MethodGet, "/api/v1/tasks", "").Body.String()
	for _, place := range []gen.Place{box, cabinet, shelf} {
		assert.Contains(t, list, want(place))
	}
	assert.Contains(t, tasks.do(t, http.MethodGet, "/api/v1/upcoming", "").Body.String(), want(cabinet), weeklyTask.ID)

	// What no task can be at, when created and when edited.
	unknown := uuid.New()
	for name, id := range map[string]uuid.UUID{
		"Home": api.home(t), "another household's": theirs.Id, "deleted": gone.Id, "unknown": unknown,
	} {
		t.Log(name)
		requireRefusal(t, tasks.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "x", "noDate", "", at(id))),
			http.StatusUnprocessableEntity, "place_not_found")
		requireRefusal(t, tasks.do(t, http.MethodPut, "/api/v1/tasks/"+task.ID, taskBody(t, "x", "noDate", "", at(id))),
			http.StatusUnprocessableEntity, "place_not_found")
	}
	requirePlace(save(task.ID, taskBody(t, "Oil it", "noDate", "", nil)), box.Id)

	cleared := save(task.ID, taskBody(t, "Oil it", "noDate", "", map[string]any{"no_place": true, "place_id": shelf.Id}))
	assert.Nil(t, cleared.PlaceID)
	assert.Nil(t, cleared.RoomID)

	// An agent: any depth, and never another household's.
	session := agent(t, s.served(t), agentsAPI{s, api.cookie}.create(t, `{"name":"Helper","access":"read_write"}`).Secret)
	body := func(more map[string]any) map[string]any {
		b := map[string]any{"title": "Oil it well", "schedule": map[string]any{"kind": "oneOff", "when": map[string]any{"mode": "noDate"}}}
		maps.Copy(b, more)
		return b
	}
	failed, text := useTool(t, session, "update_task", map[string]any{"taskId": task.ID, "body": body(at(box.Id))})
	require.False(t, failed, text)
	assert.Contains(t, text, box.Id.String())
	assert.Equal(t, "place_not_found", toolCode(t, session, "update_task", map[string]any{"taskId": task.ID, "body": body(at(theirs.Id))}))
	assert.Equal(t, "place_not_found", toolCode(t, session, "create_task", map[string]any{"body": body(at(theirs.Id))}))
	failed, text = useTool(t, session, "create_task", map[string]any{"body": body(at(shelf.Id))})
	require.False(t, failed, text)
	assert.Contains(t, text, shelf.Id.String())
	failed, text = useTool(t, session, "update_task", map[string]any{"taskId": task.ID, "body": body(map[string]any{"no_place": true})})
	require.False(t, failed, text)
	assert.NotContains(t, text, "place_id")
}

// Tasks given to a place while it is deleted end up where it was or are
// refused: never at a deleted place.
func TestATaskIsNeverLeftAtADeletedPlace(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	tasks := tasksAPI{s, api.cookie}
	garage := api.create(t, "Garage")
	for i := range 5 {
		shelf := api.add(t, garage.Id, fmt.Sprintf("Shelf %d", i))
		body := taskBody(t, "Oil", "noDate", "", map[string]any{"place_id": shelf.Id})
		var wg sync.WaitGroup
		for range 3 {
			wg.Go(func() {
				rec := tasks.do(t, http.MethodPost, "/api/v1/tasks", body)
				if rec.Code != http.StatusCreated {
					assert.Contains(t, rec.Body.String(), "place_not_found")
				}
			})
		}
		wg.Go(func() {
			assert.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, "/api/v1/places/"+shelf.Id.String(), "").Code)
		})
		wg.Wait()
	}
	var dangling int
	require.NoError(t, s.superuser.QueryRow(t.Context(),
		`SELECT count(*) FROM tasks t JOIN places p ON p.id = t.place_id WHERE p.deleted_at IS NOT NULL`).Scan(&dangling))
	assert.Zero(t, dangling)
}

// A path has at most 10 places, Home included, when adding and when moving
// a place that holds others.
func TestAPathHasAtMostTenPlaces(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	path := []uuid.UUID{api.home(t)}
	for i := 2; i <= 10; i++ {
		path = append(path, api.add(t, path[len(path)-1], fmt.Sprintf("Level %d", i)).Id)
	}
	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/places", withParent(path[9], `{"name":"Level 11"}`)), http.StatusConflict, "place_too_deep")
	box := api.create(t, "Box")
	api.add(t, box.Id, "Bag")
	requireRefusal(t, api.move(t, box.Id, path[8]), http.StatusConflict, "place_too_deep")
	assert.Equal(t, http.StatusOK, api.move(t, box.Id, path[7]).Code)
}

// Two members at once: of two moves that together make a loop, and of two
// adds of one name in one place, exactly one goes through.
func TestPlaceChangesAtOnceKeepTheTree(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	both := func(a, b func() *httptest.ResponseRecorder) (codes map[int]int, refused string) {
		answers := make([]*httptest.ResponseRecorder, 2)
		var wg sync.WaitGroup
		for i, fn := range []func() *httptest.ResponseRecorder{a, b} {
			wg.Go(func() { answers[i] = fn() })
		}
		wg.Wait()
		codes = map[int]int{}
		for _, rec := range answers {
			codes[rec.Code]++
			if rec.Code >= http.StatusBadRequest {
				refused = decodeError(t, rec).Code
			}
		}
		return codes, refused
	}
	for i := range 10 {
		x, y := api.create(t, fmt.Sprintf("X%d", i)), api.create(t, fmt.Sprintf("Y%d", i))
		inX, inY := api.add(t, x.Id, "In"), api.add(t, y.Id, "In")
		codes, refused := both(
			func() *httptest.ResponseRecorder { return api.move(t, x.Id, inY.Id) },
			func() *httptest.ResponseRecorder { return api.move(t, y.Id, inX.Id) })
		assert.Equal(t, map[int]int{http.StatusOK: 1, http.StatusConflict: 1}, codes)
		assert.Equal(t, "place_inside_itself", refused)

		add := func() *httptest.ResponseRecorder {
			return api.do(t, http.MethodPost, "/api/v1/places", withParent(home, fmt.Sprintf(`{"name":"Same %d"}`, i)))
		}
		codes, refused = both(add, add)
		assert.Equal(t, map[int]int{http.StatusCreated: 1, http.StatusConflict: 1}, codes)
		assert.Equal(t, "place_name_taken", refused)
	}
}

// Every place tool works for an agent whose token has it; a read-only token
// is not even told of the ones that change something; a tool the household
// switches off is gone; and no room tool is left.
func TestThePlaceToolsForAgents(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	cookie := s.createHousehold(t, "ada@example.com", "en")
	api, agents := placesAPI{s, cookie}, agentsAPI{s, cookie}
	home := api.home(t).String()
	served := s.served(t)
	writer := agent(t, served, agents.create(t, `{"name":"Writer","access":"read_write"}`).Secret)
	reader := agent(t, served, agents.create(t, `{"name":"Reader","access":"read"}`).Secret)
	placeTools := func(names []string) []string {
		var out []string
		for _, n := range names {
			assert.NotContains(t, n, "room")
			if strings.Contains(n, "place") {
				out = append(out, n)
			}
		}
		return out
	}
	assert.ElementsMatch(t, []string{"list_places", "create_place", "rename_place", "move_place", "reorder_places", "delete_place", "set_place_picture", "remove_place_picture"}, placeTools(listTools(t, writer)))
	assert.Equal(t, []string{"list_places"}, placeTools(listTools(t, reader)))

	use := func(tool string, args map[string]any) gen.Place {
		t.Helper()
		failed, text := useTool(t, writer, tool, args)
		require.False(t, failed, text)
		var place gen.Place
		if tool != "delete_place" && tool != "reorder_places" {
			require.NoError(t, json.Unmarshal([]byte(text), &place))
		}
		return place
	}
	garage := use("create_place", map[string]any{"body": map[string]any{"parent_id": home, "name": "Garage"}})
	shelf := use("create_place", map[string]any{"body": map[string]any{"parent_id": home, "name": "Shelf"}})
	use("reorder_places", map[string]any{"placeId": home, "body": map[string]any{"place_ids": []string{shelf.Id.String(), garage.Id.String()}}})
	assert.Equal(t, []string{"Shelf", "Garage"}, placeNames(api.rooms(t)))
	moved := use("move_place", map[string]any{"placeId": shelf.Id.String(), "body": map[string]any{"parent_id": garage.Id.String()}})
	assert.Equal(t, &garage.Id, moved.ParentId)
	assert.Equal(t, "Top shelf", use("rename_place", map[string]any{"placeId": shelf.Id.String(), "body": map[string]any{"name": "Top shelf"}}).Name)
	failed, text := useTool(t, reader, "list_places", nil)
	require.False(t, failed, text)
	var listed gen.Places
	require.NoError(t, json.Unmarshal([]byte(text), &listed))
	assert.Equal(t, api.tree(t), listed)
	assert.Equal(t, "place_inside_itself", toolCode(t, writer, "move_place", map[string]any{"placeId": garage.Id.String(), "body": map[string]any{"parent_id": shelf.Id.String()}}))
	use("delete_place", map[string]any{"placeId": garage.Id.String()})
	assert.Equal(t, []string{"Top shelf"}, placeNames(api.rooms(t)))

	require.Equal(t, http.StatusOK, agents.do(t, http.MethodPatch, agentSettingsPath, `{"switch_off":["move_place","list_places"]}`).Code)
	assert.ElementsMatch(t, []string{"create_place", "rename_place", "reorder_places", "delete_place", "set_place_picture", "remove_place_picture"}, placeTools(listTools(t, agent(t, served, agents.create(t, `{"name":"Later","access":"read_write"}`).Secret))))
	assert.ElementsMatch(t, []string{"create_place", "rename_place", "reorder_places", "delete_place", "set_place_picture", "remove_place_picture"}, placeTools(listTools(t, writer)), "for a token given before too")
	assert.Empty(t, placeTools(listTools(t, reader)))
}
