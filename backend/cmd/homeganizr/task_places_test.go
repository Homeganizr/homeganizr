package main

import (
	"context"
	"encoding/json"
	"fmt"
	"maps"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
)

// atPlaces is a one-off task's JSON with place_ids.
func atPlaces(t *testing.T, title string, places ...uuid.UUID) string {
	t.Helper()
	if places == nil {
		places = []uuid.UUID{}
	}
	return taskBody(t, title, "noDate", "", map[string]any{"place_ids": places})
}

// answered is the places of each task found anywhere in an answer, as
// "title or id: names".
func answered(t *testing.T, rec *httptest.ResponseRecorder) []string {
	t.Helper()
	require.Less(t, rec.Code, 300, rec.Body.String())
	var body any
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &body))
	var out []string
	var walk func(v any)
	walk = func(v any) {
		switch v := v.(type) {
		case []any:
			for _, inner := range v {
				walk(inner)
			}
		case map[string]any:
			if places, ok := v["places"].([]any); ok {
				names := []string{}
				for _, p := range places {
					place, ok := p.(map[string]any)
					require.True(t, ok)
					names = append(names, fmt.Sprint(place["name"]))
				}
				out = append(out, fmt.Sprintf("%s %v", v["title"], names))
			}
			for _, inner := range v {
				walk(inner)
			}
		}
	}
	walk(body)
	return out
}

func taskPlaceNames(places []gen.TaskPlace) []string {
	out := []string{}
	for _, p := range places {
		out = append(out, p.Name)
	}
	return out
}

// Every answer about a task carries its places in the order chosen.
func TestEveryTaskAnswerCarriesThePlacesInOrder(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	garage := api.create(t, "Garage")
	shelf := api.add(t, garage.Id, "Shelf")
	kitchen := api.create(t, "Kitchen")

	// The stack's day is 2026-12-05: a weekly task from the 8th is in Upcoming.
	body := withPlaceIDs(t, repeatingBody(t, "Sweep", 1, "weeks", "2026-12-08", ""), shelf.Id, kitchen.Id, garage.Id, shelf.Id)
	want := []string{"Sweep [Shelf Kitchen Garage]"}
	created := api.do(t, http.MethodPost, "/api/v1/tasks", body)
	require.Equal(t, http.StatusCreated, created.Code, created.Body.String())
	assert.Equal(t, want, answered(t, created))
	task := decodeAs[gen.SavedTask](t, created, http.StatusCreated)
	assert.Equal(t, []uuid.UUID{garage.Id, kitchen.Id, garage.Id},
		[]uuid.UUID{task.Places[0].RoomId, task.Places[1].RoomId, task.Places[2].RoomId})

	get := func(path string) []string { t.Helper(); return answered(t, api.do(t, http.MethodGet, path, "")) }
	assert.Equal(t, want, get(taskPath(task.Id)))
	assert.Equal(t, want, get("/api/v1/tasks"), "running")
	assert.Equal(t, want, get("/api/v1/upcoming"))
	act := func(action string) []string {
		t.Helper()
		return answered(t, api.do(t, http.MethodPost, taskPath(task.Id)+"/"+action, ""))
	}
	assert.Equal(t, want, act("pause"))
	assert.Equal(t, want, act("pause"), "paused already")
	assert.Equal(t, want, get("/api/v1/tasks"), "paused")
	assert.Equal(t, want, act("resume"))
	assert.Equal(t, want, act("resume"), "running already")

	now := decodeAs[gen.SavedTask](t, api.do(t, http.MethodPost, "/api/v1/tasks", atPlaces(t, "Mop", kitchen.Id, shelf.Id)), http.StatusCreated)
	assert.Contains(t, get("/api/v1/now"), "Mop [Kitchen Shelf]")

	// Left out they stay; the same set in another order is a change.
	edit := func(body string) []string {
		t.Helper()
		return answered(t, api.do(t, http.MethodPut, taskPath(now.Id), body))
	}
	assert.Equal(t, []string{"Mop [Kitchen Shelf]"}, edit(taskBody(t, "Mop", "noDate", "", nil)))
	assert.Equal(t, []string{"Mop [Shelf Kitchen]"}, edit(atPlaces(t, "Mop", shelf.Id, kitchen.Id)))
	assert.Equal(t, []string{"Mop [Shelf Kitchen]"}, get(taskPath(now.Id)))
	assert.Equal(t, []string{"Mop []"}, edit(atPlaces(t, "Mop")))
	assert.Contains(t, get("/api/v1/now"), "Mop []")
}

// withPlaceIDs adds place_ids to a task's JSON.
func withPlaceIDs(t *testing.T, body string, places ...uuid.UUID) string {
	t.Helper()
	var fields map[string]any
	require.NoError(t, json.Unmarshal([]byte(body), &fields))
	fields["place_ids"] = places
	out, err := json.Marshal(fields)
	require.NoError(t, err)
	return string(out)
}

func TestWhatATaskCannotBeAt(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.MaxBodyBytes = 1 << 20
	s := newAppStack(t, cfg)
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	ids := make([]uuid.UUID, service.MaxTaskPlaces+1)
	for i := range ids {
		ids[i] = api.create(t, fmt.Sprintf("Room %02d", i)).Id
	}
	gone := api.create(t, "Gone")
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, "/api/v1/places/"+gone.Id.String(), "").Code)
	task := api.addTask(t, atPlaces(t, "Before", append(ids[:10:10], ids[:10]...)...))
	assert.Len(t, task.Places, 10, "a repeated id counts once")

	with := func(member string) string {
		return `{"title":"x","schedule":{"kind":"oneOff","when":{"mode":"noDate"}},` + member + `}`
	}
	for name, c := range map[string]struct {
		body   string
		status int
		code   string
	}{
		"eleven":           {atPlaces(t, "x", ids...), http.StatusUnprocessableEntity, "too_many_task_places"},
		"Home":             {atPlaces(t, "x", api.home(t)), http.StatusUnprocessableEntity, "place_not_found"},
		"deleted":          {atPlaces(t, "x", ids[0], gone.Id), http.StatusUnprocessableEntity, "place_not_found"},
		"unknown":          {atPlaces(t, "x", uuid.New()), http.StatusUnprocessableEntity, "place_not_found"},
		"null":             {with(`"place_ids":null`), http.StatusBadRequest, "invalid_request"},
		"the old place_id": {with(`"place_id":"` + ids[0].String() + `"`), http.StatusBadRequest, "invalid_request"},
		"the old no_place": {with(`"no_place":true`), http.StatusBadRequest, "invalid_request"},
	} {
		t.Log(name)
		requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/tasks", c.body), c.status, c.code)
		requireRefusal(t, api.do(t, http.MethodPut, taskPath(task.Id), c.body), c.status, c.code)
	}
	kept := api.task(t, task.Id)
	assert.Equal(t, "Before", kept.Title)
	assert.Equal(t, task.Places, kept.Places)
	assert.Equal(t, 1, s.rows(t, "tasks"))
}

// Tasks given to a place while it is deleted end up where it
// was or are refused: never at a deleted place.
func TestATaskIsNeverLeftAtADeletedPlace(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	garage := api.create(t, "Garage")
	for i := range 5 {
		shelf := api.add(t, garage.Id, fmt.Sprintf("Shelf %d", i))
		body := atPlaces(t, "Oil", shelf.Id)
		var wg sync.WaitGroup
		for range 3 {
			wg.Go(func() {
				rec := api.do(t, http.MethodPost, "/api/v1/tasks", body)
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
	assert.Zero(t, s.rows(t, `task_places l JOIN places p ON p.id = l.place_id WHERE l.deleted_at IS NULL AND p.deleted_at IS NOT NULL`))
}

// A task edit that has named the place but is not committed holds it: the
// deletion waits, then takes the new link away too.
func TestAPlaceDeletedDuringAnEditThatNamesIt(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	room := api.create(t, "Room")
	task := api.addTask(t, atPlaces(t, "t"))
	var ada uuid.UUID
	require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT id FROM members`).Scan(&ada))

	rec := s.during(t, func(ctx context.Context) error {
		return postgres.NewTaskRepository().SetPlaces(ctx, task.Id, []uuid.UUID{room.Id}, ada, s.clock.Now())
	}, func() *httptest.ResponseRecorder {
		return api.do(t, http.MethodDelete, "/api/v1/places/"+room.Id.String(), "")
	})
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	assert.Equal(t, 1, s.rows(t, "task_places"), "the link was made")
	assert.Empty(t, api.task(t, task.Id).Places, "and taken away")
}

// The other way round: the edit waits for the deletion, and is refused.
func TestAnEditThatNamesAPlaceBeingDeleted(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	room := api.create(t, "Room")
	task := api.addTask(t, atPlaces(t, "Before"))
	var ada uuid.UUID
	require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT id FROM members`).Scan(&ada))

	rec := s.during(t, func(ctx context.Context) error {
		return postgres.NewPlaceRepository().Delete(ctx, room.Id, ada, s.clock.Now())
	}, func() *httptest.ResponseRecorder {
		return api.do(t, http.MethodPut, taskPath(task.Id), atPlaces(t, "After", room.Id))
	})
	requireRefusal(t, rec, http.StatusUnprocessableEntity, "place_not_found")
	assert.Zero(t, s.rows(t, "task_places"))
	assert.Equal(t, "Before", api.task(t, task.Id).Title)
}

func TestAnAgentNamesPlacesInTasks(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	cookie := s.createHousehold(t, "ada@example.com", "en")
	api := placesAPI{s, cookie}
	garage := api.create(t, "Garage")
	box := api.add(t, garage.Id, "Box")
	session := agent(t, s.served(t), agentsAPI{s, cookie}.create(t, `{"name":"writer","access":"read_write"}`).Secret)
	body := func(more map[string]any) map[string]any {
		b := map[string]any{"title": "Oil", "schedule": map[string]any{"kind": "oneOff", "when": map[string]any{"mode": "noDate"}}}
		maps.Copy(b, more)
		return b
	}
	at := func(ids ...uuid.UUID) map[string]any { return body(map[string]any{"place_ids": ids}) }
	use := func(tool string, args map[string]any, want ...string) uuid.UUID {
		t.Helper()
		failed, text := useTool(t, session, tool, args)
		require.False(t, failed, "%s: %s", tool, text)
		var task gen.TaskDetail
		require.NoError(t, json.Unmarshal([]byte(text), &task), text)
		assert.Equal(t, append([]string{}, want...), taskPlaceNames(task.Places), tool)
		return task.Id
	}

	id := use("create_task", map[string]any{"body": at(box.Id, garage.Id)}, "Box", "Garage")
	use("update_task", map[string]any{"taskId": id, "body": body(nil)}, "Box", "Garage")
	use("get_task", map[string]any{"taskId": id}, "Box", "Garage")
	assert.Equal(t, "place_not_found", toolCode(t, session, "update_task", map[string]any{"taskId": id, "body": at(uuid.New())}))
	assert.Equal(t, "place_not_found", toolCode(t, session, "create_task", map[string]any{"body": at(api.home(t))}))
	use("update_task", map[string]any{"taskId": id, "body": body(map[string]any{"place_ids": []uuid.UUID{}})})
}
