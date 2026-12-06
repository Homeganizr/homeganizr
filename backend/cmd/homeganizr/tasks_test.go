package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// tasksAPI calls the task operations as one signed-in member.
type tasksAPI struct {
	s      appStack
	cookie *http.Cookie
}

func (a tasksAPI) do(t *testing.T, method, target, body string) *httptest.ResponseRecorder {
	t.Helper()
	return a.s.call(t, method, target, body, "Cookie", cookieHeader(a.cookie))
}

// nowView is Now as the contract sends it, read loosely: the tests check
// what a screen reads.
type nowView struct {
	Today     string   `json:"today"`
	DueToday  []nowRow `json:"due_today"`
	StillOpen []nowRow `json:"still_open"`
	AnyTime   []nowRow `json:"any_time"`
}

type nowRow struct {
	OccurrenceID string `json:"occurrence_id"`
	TaskID       string `json:"task_id"`
	Title        string `json:"title"`
	Date         string `json:"date"`
	Assignee     *struct {
		ID   string `json:"id"`
		Name string `json:"name"`
	} `json:"assignee"`
	Room *struct {
		ID   string `json:"id"`
		Name string `json:"name"`
	} `json:"room"`
}

type taskView struct {
	ID         string  `json:"id"`
	Title      string  `json:"title"`
	Notes      *string `json:"notes"`
	AssigneeID *string `json:"assignee_id"`
	RoomID     *string `json:"room_id"`
	Schedule   struct {
		Kind string `json:"kind"`
		When struct {
			Mode string `json:"mode"`
			Date string `json:"date"`
		} `json:"when"`
	} `json:"schedule"`
}

func titles(rows []nowRow) []string {
	out := make([]string, len(rows))
	for i, r := range rows {
		out[i] = r.Title
	}
	return out
}

func (a tasksAPI) now(t *testing.T) nowView {
	t.Helper()
	rec := a.do(t, http.MethodGet, "/api/v1/now", "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	var n nowView
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &n), rec.Body.String())
	return n
}

// taskBody is a task's JSON: mode is scheduledDay, deadline or noDate.
func taskBody(t *testing.T, title, mode, date string, extra map[string]any) string {
	t.Helper()
	when := map[string]any{"mode": mode}
	if date != "" {
		when["date"] = date
	}
	body := map[string]any{"title": title, "schedule": map[string]any{"kind": "oneOff", "when": when}}
	for k, v := range extra {
		body[k] = v
	}
	b, err := json.Marshal(body)
	require.NoError(t, err)
	return string(b)
}

func (a tasksAPI) create(t *testing.T, body string) taskView {
	t.Helper()
	rec := a.do(t, http.MethodPost, "/api/v1/tasks", body)
	require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
	var task taskView
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &task), rec.Body.String())
	return task
}

func occurrencePath(id, action string) string {
	return "/api/v1/occurrences/" + id + "/" + action
}

// The whole life of one-off tasks, through the app as serve wires it, on
// the household's day (Europe/Paris; the clock is 2026-12-05 09:00 UTC).
func TestTasksFromCreationToUndo(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	me := decodeMe(t, api.do(t, http.MethodGet, "/api/v1/me", ""))

	empty := api.now(t)
	assert.Equal(t, "2026-12-05", empty.Today)
	raw := api.do(t, http.MethodGet, "/api/v1/now", "").Body.String()
	assert.JSONEq(t, `{"today":"2026-12-05","due_today":[],"still_open":[],"any_time":[]}`, raw, "empty sections are empty lists")

	rec := api.do(t, http.MethodGet, "/api/v1/members", "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.JSONEq(t, fmt.Sprintf(`[{"id":%q,"name":"Ada","colour":%q}]`, me.Member.Id, me.Member.Colour), rec.Body.String())

	room := roomsAPI{s, api.cookie}.create(t, "Kitchen")
	bins := api.create(t, taskBody(t, "  Take the bins out ", "scheduledDay", "2026-12-05", map[string]any{
		"notes": "Blue lid\r\nfirst", "assignee_id": me.Member.Id, "room_id": room.Id,
	}))
	assert.Equal(t, "Take the bins out", bins.Title)
	require.NotNil(t, bins.Notes)
	assert.Equal(t, "Blue lid\nfirst", *bins.Notes)
	api.create(t, taskBody(t, "Book the vet", "deadline", "2026-12-09", nil))
	api.create(t, taskBody(t, "Fix the shelf", "noDate", "", nil))
	api.create(t, taskBody(t, "Call the plumber", "deadline", "2026-12-05", nil))
	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "Late", "scheduledDay", "2026-12-04", nil)),
		http.StatusUnprocessableEntity, "invalid_schedule")
	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "   ", "noDate", "", nil)),
		http.StatusUnprocessableEntity, "invalid_title")

	now := api.now(t)
	assert.Equal(t, []string{"Take the bins out", "Call the plumber"}, titles(now.DueToday), "in creation order")
	assert.Empty(t, now.StillOpen)
	assert.Equal(t, []string{"Book the vet", "Fix the shelf"}, titles(now.AnyTime), "deadline first, then no date")
	row := now.DueToday[0]
	require.NotNil(t, row.Assignee)
	assert.Equal(t, "Ada", row.Assignee.Name)
	require.NotNil(t, row.Room)
	assert.Equal(t, "Kitchen", row.Room.Name)

	// The day turns in Paris, not in UTC: at 23:30 UTC it is already the 6th.
	s.clock.Advance(14*time.Hour + 30*time.Minute)
	now = api.now(t)
	assert.Equal(t, "2026-12-06", now.Today)
	assert.Empty(t, now.DueToday)
	assert.Equal(t, []string{"Take the bins out", "Call the plumber"}, titles(now.StillOpen))

	// Read, then edit to a later day: it leaves Still open for Any time.
	rec = api.do(t, http.MethodGet, "/api/v1/tasks/"+bins.ID, "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	rec = api.do(t, http.MethodPut, "/api/v1/tasks/"+bins.ID, taskBody(t, "Bins", "deadline", "2026-12-07", nil))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	var edited taskView
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &edited))
	assert.Equal(t, "Bins", edited.Title)
	assert.Nil(t, edited.Notes, "a field left out is emptied")
	assert.Nil(t, edited.RoomID)
	now = api.now(t)
	assert.Equal(t, []string{"Call the plumber"}, titles(now.StillOpen))
	assert.Equal(t, []string{"Bins", "Book the vet", "Fix the shelf"}, titles(now.AnyTime))

	// Complete, refuse a second time, undo, discard.
	occ := now.AnyTime[0].OccurrenceID
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodPost, occurrencePath(occ, "complete"), "").Code)
	assert.Equal(t, []string{"Book the vet", "Fix the shelf"}, titles(api.now(t).AnyTime))
	requireRefusal(t, api.do(t, http.MethodPost, occurrencePath(occ, "complete"), ""), http.StatusConflict, "occurrence_not_open")
	requireRefusal(t, api.do(t, http.MethodPost, occurrencePath(occ, "discard"), ""), http.StatusConflict, "occurrence_not_open")
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodPost, occurrencePath(occ, "undo"), "").Code)
	assert.Equal(t, []string{"Bins", "Book the vet", "Fix the shelf"}, titles(api.now(t).AnyTime))
	requireRefusal(t, api.do(t, http.MethodPost, occurrencePath(occ, "undo"), ""), http.StatusConflict, "cannot_undo")
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodPost, occurrencePath(occ, "discard"), "").Code)
	assert.Equal(t, []string{"Book the vet", "Fix the shelf"}, titles(api.now(t).AnyTime))

	// Past the undo window, it is final.
	s.clock.Advance(11 * time.Second)
	requireRefusal(t, api.do(t, http.MethodPost, occurrencePath(occ, "undo"), ""), http.StatusConflict, "cannot_undo")

	// Unknown ids.
	requireRefusal(t, api.do(t, http.MethodGet, "/api/v1/tasks/"+uuid.NewString(), ""), http.StatusNotFound, "task_not_found")
	requireRefusal(t, api.do(t, http.MethodPost, occurrencePath(uuid.NewString(), "complete"), ""), http.StatusNotFound, "occurrence_not_found")
	requireRefusal(t, api.do(t, http.MethodPost, occurrencePath(uuid.NewString(), "undo"), ""), http.StatusNotFound, "occurrence_not_found")

	// What the database keeps: the discarded occurrence and the superseded
	// one, never shown.
	var states []string
	rows, err := s.admin.Query(t.Context(), `SELECT state FROM occurrences WHERE task_id = $1 ORDER BY created_at, state`, bins.ID)
	require.NoError(t, err)
	for rows.Next() {
		var st string
		require.NoError(t, rows.Scan(&st))
		states = append(states, st)
	}
	require.NoError(t, rows.Err())
	assert.ElementsMatch(t, []string{"superseded", "discarded"}, states)

	// Logged with ids, never what was typed.
	assert.Len(t, s.logs.Find("task created"), 4)
	assert.Len(t, s.logs.Find("task updated"), 1)
	assert.Len(t, s.logs.Find("occurrence completed"), 1)
	assert.Len(t, s.logs.Find("occurrence discarded"), 1)
	assert.Len(t, s.logs.Find("occurrence reopened"), 1)
	assert.Equal(t, occ, s.logs.Find("occurrence discarded")[0].Str(observability.KeyOccurrenceID))
	assert.Equal(t, bins.ID, s.logs.Find("task updated")[0].Str(observability.KeyTaskID))
	for _, typed := range []string{"Take the bins out", "Blue lid", "Book the vet", "Fix the shelf", "plumber"} {
		assert.NotContains(t, s.logs.Text(), typed)
	}
}

// Another household's ids are answered exactly like unknown ones, and its
// members and rooms cannot be used.
func TestTasksStayInTheirHousehold(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	ada := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	bea := tasksAPI{s, s.createHousehold(t, "bea@example.com", "en")}
	adaMe := decodeMe(t, ada.do(t, http.MethodGet, "/api/v1/me", ""))
	adaRoom := roomsAPI{s, ada.cookie}.create(t, "Kitchen")
	task := ada.create(t, taskBody(t, "Ada's", "noDate", "", nil))
	occ := ada.now(t).AnyTime[0].OccurrenceID

	unknown := func(target, method string) {
		t.Helper()
		mine := bea.do(t, method, target, taskBody(t, "x", "noDate", "", nil))
		assert.Equal(t, http.StatusNotFound, mine.Code, target)
	}
	unknown("/api/v1/tasks/"+task.ID, http.MethodGet)
	unknown("/api/v1/tasks/"+task.ID, http.MethodPut)
	for _, action := range []string{"complete", "discard", "undo"} {
		e := requireRefusal(t, bea.do(t, http.MethodPost, occurrencePath(occ, action), ""), http.StatusNotFound, "occurrence_not_found")
		u := requireRefusal(t, bea.do(t, http.MethodPost, occurrencePath(uuid.NewString(), action), ""), http.StatusNotFound, "occurrence_not_found")
		assert.Equal(t, u, e, "the same answer as for an id that does not exist")
	}
	requireRefusal(t, bea.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "x", "noDate", "", map[string]any{"room_id": adaRoom.Id})),
		http.StatusUnprocessableEntity, "room_not_found")
	requireRefusal(t, bea.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "x", "noDate", "", map[string]any{"assignee_id": adaMe.Member.Id})),
		http.StatusUnprocessableEntity, "member_not_found")
	assert.Empty(t, bea.now(t).AnyTime)
	assert.Len(t, ada.now(t).AnyTime, 1, "Ada's task is untouched")

	// Signed out: nothing.
	for _, req := range [][2]string{
		{http.MethodGet, "/api/v1/now"}, {http.MethodGet, "/api/v1/members"}, {http.MethodPost, "/api/v1/tasks"},
		{http.MethodGet, "/api/v1/tasks/" + task.ID}, {http.MethodPut, "/api/v1/tasks/" + task.ID},
		{http.MethodPost, occurrencePath(occ, "complete")}, {http.MethodPost, occurrencePath(occ, "undo")},
	} {
		requireRefusal(t, s.call(t, req[0], req[1], taskBody(t, "x", "noDate", "", nil)), http.StatusUnauthorized, "not_signed_in")
	}
}

// Removing a room or a member keeps their tasks, without the room or the
// member.
func TestRemovingARoomKeepsItsTasks(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	room := roomsAPI{s, api.cookie}.create(t, "Kitchen")
	task := api.create(t, taskBody(t, "Mop", "noDate", "", map[string]any{"room_id": room.Id}))
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, "/api/v1/rooms/"+room.Id.String(), "").Code)
	rec := api.do(t, http.MethodGet, "/api/v1/tasks/"+task.ID, "")
	require.Equal(t, http.StatusOK, rec.Code)
	assert.NotContains(t, rec.Body.String(), "room_id")
	assert.Nil(t, api.now(t).AnyTime[0].Room)
}

// Two members completing the same task at the same moment: one wins, the
// other is told it is no longer open.
func TestRacingCompletes(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	api.create(t, taskBody(t, "Once", "noDate", "", nil))
	occ := api.now(t).AnyTime[0].OccurrenceID

	const tries = 8
	codes := make([]int, tries)
	var wg sync.WaitGroup
	for i := range tries {
		wg.Go(func() {
			action := "complete"
			if i%2 == 1 {
				action = "discard"
			}
			codes[i] = api.do(t, http.MethodPost, occurrencePath(occ, action), "").Code
		})
	}
	wg.Wait()
	won := 0
	for _, c := range codes {
		if c == http.StatusNoContent {
			won++
			continue
		}
		assert.Equal(t, http.StatusConflict, c)
	}
	assert.Equal(t, 1, won, "%v", codes)
	var closed int
	require.NoError(t, s.admin.QueryRow(t.Context(), `SELECT count(*) FROM occurrences WHERE state <> 'open'`).Scan(&closed))
	assert.Equal(t, 1, closed)
}

// The ceiling on open tasks holds when members add at the same moment.
func TestTaskCeilingHoldsUnderConcurrentAdds(t *testing.T) {
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	me := decodeMe(t, api.do(t, http.MethodGet, "/api/v1/me", ""))
	_, err := s.admin.Exec(t.Context(), `WITH t AS (
			INSERT INTO tasks (id, household_id, title, schedule_kind, one_off_mode)
			SELECT gen_random_uuid(), $1, 'Task ' || n, 'one_off', 'no_date' FROM generate_series(1, 998) AS n
			RETURNING id, household_id)
		INSERT INTO occurrences (id, household_id, task_id, state) SELECT gen_random_uuid(), household_id, id, 'open' FROM t`, me.Household.Id)
	require.NoError(t, err)

	const tries = 12
	codes := make([]int, tries)
	var wg sync.WaitGroup
	for i := range tries {
		wg.Go(func() {
			codes[i] = api.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, fmt.Sprintf("New %d", i), "noDate", "", nil)).Code
		})
	}
	wg.Wait()
	created := 0
	for _, c := range codes {
		if c == http.StatusCreated {
			created++
			continue
		}
		assert.Contains(t, []int{http.StatusConflict, http.StatusServiceUnavailable}, c)
	}
	assert.Equal(t, 2, created, "%v", codes)
	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "One more", "noDate", "", nil)), http.StatusConflict, "too_many_tasks")
	var open int
	require.NoError(t, s.admin.QueryRow(t.Context(), `SELECT count(*) FROM occurrences WHERE state = 'open'`).Scan(&open))
	assert.Equal(t, 1000, open)
	refused := s.logs.Find("request refused")
	require.NotEmpty(t, refused)
}

// Too many changes in a row are slowed down, with a time to wait.
func TestTaskWritesAreRateLimited(t *testing.T) {
	cfg := appConfig(testHTTPConfig())
	cfg.Tasks.WriteRatePerMinute, cfg.Tasks.WriteBurst = 1, 2
	s := newAppStack(t, cfg)
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	api.create(t, taskBody(t, "One", "noDate", "", nil))
	api.create(t, taskBody(t, "Two", "noDate", "", nil))
	rec := api.do(t, http.MethodPost, "/api/v1/tasks", taskBody(t, "Three", "noDate", "", nil))
	requireRefusal(t, rec, http.StatusTooManyRequests, "too_many_requests")
	assert.NotEmpty(t, rec.Header().Get("Retry-After"))
	assert.Equal(t, http.StatusOK, api.do(t, http.MethodGet, "/api/v1/now", "").Code, "reading is not limited")
}

func TestLiveTasksChangedReachesTheHousehold(t *testing.T) {
	s := newLiveStack(t, liveConfig())
	adaCookie := s.createHousehold(t, "ada@example.com", "en")
	ada := tasksAPI{s.appStack, adaCookie}
	phone := s.signIn(t, "ada@example.com")
	beaCookie := s.createHousehold(t, "bea@example.com", "en")
	bea := tasksAPI{s.appStack, beaCookie}

	first, second, other := s.open(t, adaCookie), s.open(t, phone), s.open(t, beaCookie)
	next := func(want ...string) {
		if want == nil {
			want = []string{}
		}
		t.Helper()
		for _, l := range []*liveClient{first, second} {
			m := l.next(t)
			require.Equal(t, "tasks.changed", m.typ)
			assert.JSONEq(t, `{"type":"tasks.changed"}`, string(m.raw), "a signal with nothing in it")
		}
		assert.Equal(t, want, titles(ada.now(t).AnyTime), "what is read after it is the current Now")
	}

	task := ada.create(t, taskBody(t, "Water the plants", "noDate", "", nil))
	next("Water the plants")
	require.Equal(t, http.StatusOK, ada.do(t, http.MethodPut, "/api/v1/tasks/"+task.ID, taskBody(t, "Water the ferns", "noDate", "", nil)).Code)
	next("Water the ferns")
	occ := ada.now(t).AnyTime[0].OccurrenceID
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodPost, occurrencePath(occ, "complete"), "").Code)
	next()
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodPost, occurrencePath(occ, "undo"), "").Code)
	next("Water the ferns")
	require.Equal(t, http.StatusNoContent, ada.do(t, http.MethodPost, occurrencePath(occ, "discard"), "").Code)
	next()

	// A refused change publishes nothing.
	requireRefusal(t, ada.do(t, http.MethodPost, occurrencePath(occ, "complete"), ""), http.StatusConflict, "occurrence_not_open")
	ada.create(t, taskBody(t, "Next", "noDate", "", nil))
	next("Next")

	bea.create(t, taskBody(t, "Mine", "noDate", "", nil))
	m := other.next(t)
	require.Equal(t, "tasks.changed", m.typ, "the other household's first message is its own")
	assert.NotContains(t, s.logs.Text(), "Water the")
	assert.Contains(t, s.scrape(t), `homeganizr_live_events_delivered_total{type="tasks.changed"}`)
}
