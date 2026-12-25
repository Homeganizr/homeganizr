package main

import (
	"context"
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

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
)

func taskPath(id uuid.UUID) string { return "/api/v1/tasks/" + id.String() }

// naming is a one-off task's JSON with item_ids.
func naming(t *testing.T, title string, items ...uuid.UUID) string {
	t.Helper()
	if items == nil {
		items = []uuid.UUID{}
	}
	return taskBody(t, title, "noDate", "", map[string]any{"item_ids": items})
}

// withItems adds item_ids to a task's JSON.
func withItems(t *testing.T, body string, items ...uuid.UUID) string {
	t.Helper()
	var fields map[string]any
	require.NoError(t, json.Unmarshal([]byte(body), &fields))
	fields["item_ids"] = items
	out, err := json.Marshal(fields)
	require.NoError(t, err)
	return string(out)
}

func (p placesAPI) addTask(t *testing.T, body string) gen.SavedTask {
	t.Helper()
	return decodeAs[gen.SavedTask](t, p.do(t, http.MethodPost, "/api/v1/tasks", body), http.StatusCreated)
}

func (p placesAPI) editTask(t *testing.T, id uuid.UUID, body string) gen.SavedTask {
	t.Helper()
	return decodeAs[gen.SavedTask](t, p.do(t, http.MethodPut, taskPath(id), body), http.StatusOK)
}

func (p placesAPI) task(t *testing.T, id uuid.UUID) gen.TaskDetail {
	t.Helper()
	return decodeAs[gen.TaskDetail](t, p.do(t, http.MethodGet, taskPath(id), ""), http.StatusOK)
}

func (p placesAPI) item(t *testing.T, id uuid.UUID) gen.ItemDetail {
	t.Helper()
	return decodeAs[gen.ItemDetail](t, p.do(t, http.MethodGet, itemPath(id), ""), http.StatusOK)
}

// itemTasks lists an item's tasks, each as "title: next date".
func itemTasks(item gen.ItemDetail) []string {
	out := []string{}
	for _, task := range item.Tasks {
		line := task.Title + ":"
		if task.Paused {
			line += " paused"
		}
		if task.Next != nil {
			line += " " + string(*task.Next)
		}
		if task.NextDate != nil {
			line += " " + task.NextDate.String()
		}
		out = append(out, line)
	}
	return out
}

// linksToDeleted counts the current links that point at a deleted item or
// task.
func (s appStack) linksToDeleted(t *testing.T) int {
	t.Helper()
	return s.rows(t, `task_items l JOIN items i ON i.id = l.item_id JOIN tasks t ON t.id = l.task_id
		WHERE l.deleted_at IS NULL AND (i.deleted_at IS NOT NULL OR t.deleted_at IS NOT NULL)`)
}

func TestATaskNamesItems(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	garage := api.create(t, "Garage")
	filter := api.addItem(t, garage.Id, "Filter", `,"notes":"secret","quantity":1,"minimum":2,"expires_on":"2026-12-06"`)
	ladder := api.addItem(t, home, "\u00c9chelle", "")
	tape := api.addItem(t, home, "Tape", "")

	assert.Empty(t, api.addTask(t, taskBody(t, "None", "noDate", "", nil)).Items)
	task := api.addTask(t, naming(t, "Change filters", tape.Id, filter.Id, ladder.Id, tape.Id))
	want := []string{"Home : \u00c9chelle", "Home > Garage : Filter", "Home : Tape"}
	assert.Equal(t, want, located(task.Items))
	assert.Equal(t, task.Items, api.task(t, task.Id).Items)
	raw, err := json.Marshal(task.Items[1])
	require.NoError(t, err)
	assert.JSONEq(t, `{"id":"`+filter.Id.String()+`","place_id":"`+garage.Id.String()+`","name":"Filter","quantity":1,"minimum":2,
		"expires_on":"2026-12-06","path":[{"id":"`+home.String()+`","name":"Home"},{"id":"`+garage.Id.String()+`","name":"Garage"}]}`, string(raw), "no notes")

	// An edit that says nothing of the items keeps them.
	assert.Equal(t, want, located(api.editTask(t, task.Id, taskBody(t, "Filters", "deadline", "2026-12-09", nil)).Items))

	// Neither a completion, nor an undo, nor a discard changes an item.
	before := api.do(t, http.MethodGet, itemPath(filter.Id), "").Body.String()
	occ := s.openOccurrence(t, task.Id.String())
	for _, action := range []string{"complete", "undo", "discard", "undo"} {
		require.Less(t, api.do(t, http.MethodPost, occurrencePath(occ, action), "").Code, 300)
		var untouched bool
		require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT quantity = 1 AND updated_at = created_at AND deleted_at IS NULL FROM items WHERE id = $1`, filter.Id).Scan(&untouched))
		assert.True(t, untouched, action)
	}
	assert.Equal(t, before, api.do(t, http.MethodGet, itemPath(filter.Id), "").Body.String())
	assert.Equal(t, want, located(api.task(t, task.Id).Items))

	// Refused, and nothing is saved of the edit.
	gone := api.addItem(t, home, "Gone", "")
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPath(gone.Id), "").Code)
	for _, id := range []uuid.UUID{gone.Id, uuid.New()} {
		for _, call := range [][2]string{{http.MethodPost, "/api/v1/tasks"}, {http.MethodPut, taskPath(task.Id)}} {
			requireRefusal(t, api.do(t, call[0], call[1], naming(t, "Refused", tape.Id, id)), http.StatusUnprocessableEntity, "item_not_found")
		}
	}
	kept := api.task(t, task.Id)
	assert.Equal(t, "Filters", kept.Title)
	assert.Equal(t, want, located(kept.Items))
	assert.Equal(t, 2, s.rows(t, "tasks"))

	// Replaced, followed when the item moves, then emptied.
	assert.Equal(t, []string{"Home : Tape"}, located(api.editTask(t, task.Id, naming(t, "Filters", tape.Id)).Items))
	assert.Empty(t, api.item(t, filter.Id).Tasks)
	require.Equal(t, http.StatusOK, api.moveItem(t, tape.Id, garage.Id).Code)
	assert.Equal(t, []string{"Home > Garage : Tape"}, located(api.task(t, task.Id).Items))
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, "/api/v1/places/"+garage.Id.String(), "").Code)
	assert.Equal(t, []string{"Home : Tape"}, located(api.task(t, task.Id).Items))
	assert.Empty(t, api.editTask(t, task.Id, naming(t, "Filters")).Items)
}

// The second pause and the second resume change nothing, and answer the same.
func TestPausingAndResumingAnswerTheItemsOfATask(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	filter := api.addItem(t, api.home(t), "Filter", "")
	task := api.addTask(t, withItems(t, repeatingBody(t, "Change filters", 1, "weeks", "2026-12-05", ""), filter.Id))
	for _, action := range []string{"pause", "pause", "resume", "resume"} {
		saved := decodeAs[gen.SavedTask](t, api.do(t, http.MethodPost, taskPath(task.Id)+"/"+action, ""), http.StatusOK)
		assert.Equal(t, action == "pause", saved.Paused)
		assert.Equal(t, []string{"Home : Filter"}, located(saved.Items), action)
	}
}

func TestATaskNamesTwentyItemsAtMost(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.MaxBodyBytes = 1 << 20
	s := newAppStack(t, cfg)
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	ids := make([]uuid.UUID, service.MaxTaskItems+1)
	for i := range ids {
		ids[i] = api.addItem(t, home, fmt.Sprintf("Item %02d", i), "").Id
	}
	task := api.addTask(t, naming(t, "t", append(ids[:20:20], ids[:20]...)...))
	assert.Len(t, task.Items, 20)
	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/tasks", naming(t, "t", ids...)), http.StatusUnprocessableEntity, "too_many_task_items")
	requireRefusal(t, api.do(t, http.MethodPut, taskPath(task.Id), naming(t, "t", ids...)), http.StatusUnprocessableEntity, "too_many_task_items")
	assert.Len(t, api.task(t, task.Id).Items, 20)
	many := make([]uuid.UUID, 101)
	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/tasks", naming(t, "t", many...)), http.StatusBadRequest, "invalid_request")
}

func TestDeletingAnItemOrATaskTakesTheLinkAway(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	home := api.home(t)
	filter, tape := api.addItem(t, home, "Filter", ""), api.addItem(t, home, "Tape", "")
	first := api.addTask(t, naming(t, "First", filter.Id, tape.Id))
	second := api.addTask(t, naming(t, "Second", filter.Id))
	assert.Equal(t, []string{"First: any_time", "Second: any_time"}, itemTasks(api.item(t, filter.Id)))

	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, itemPath(filter.Id), "").Code)
	assert.Equal(t, []string{"Home : Tape"}, located(api.task(t, first.Id).Items))
	assert.Empty(t, api.task(t, second.Id).Items)

	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, taskPath(first.Id), "").Code)
	assert.Empty(t, api.item(t, tape.Id).Tasks)
	assert.Zero(t, s.rows(t, "task_items WHERE deleted_at IS NULL"))
	assert.Equal(t, 3, s.rows(t, "task_items WHERE deleted_by IS NOT NULL"), "the links are kept, marked")
}

// The stack's clock is at 2026-12-05 09:00 UTC; the household is in Paris.
func TestTheTasksOfAnItem(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	filter := api.addItem(t, api.home(t), "Filter", "")
	add := func(body string) gen.SavedTask { t.Helper(); return api.addTask(t, withItems(t, body, filter.Id)) }

	assert.Contains(t, api.do(t, http.MethodGet, itemPath(filter.Id), "").Body.String(), `"tasks":[]`)
	api.addTask(t, taskBody(t, "Another item's", "noDate", "", nil))
	for _, title := range []string{"b asleep", "A asleep"} {
		task := add(repeatingBody(t, title, 1, "weeks", "2026-12-05", ""))
		require.Equal(t, http.StatusOK, api.do(t, http.MethodPost, taskPath(task.Id)+"/pause", "").Code)
	}
	add(taskBody(t, "Whenever", "noDate", "", nil))
	add(taskBody(t, "Deadline", "deadline", "2026-12-09", nil))
	add(repeatingBody(t, "Later", 1, "weeks", "2026-12-08", ""))
	add(calendarBody(t, "Daily", "2026-12-05", nil, "autoDiscard", ""))
	add(taskBody(t, "Stays", "scheduledDay", "2026-12-05", nil))
	ended := add(repeatingBody(t, "Ended", 1, "weeks", "2026-12-05", "2026-12-06"))
	require.Equal(t, http.StatusOK, api.do(t, http.MethodPost, occurrencePath(s.openOccurrence(t, ended.Id.String()), "complete"), "").Code)
	oneDay := add(calendarBody(t, "Expires for good", "2026-12-05", nil, "autoDiscard", "2026-12-05"))
	deleted := add(taskBody(t, "Deleted", "noDate", "", nil))
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, taskPath(deleted.Id), "").Code)

	assert.Equal(t, []string{
		"Daily: today", "Stays: today", "Expires for good: today", "Later: date 2026-12-08", "Deadline: deadline 2026-12-09", "Whenever: any_time",
		"A asleep: paused", "b asleep: paused",
	}, itemTasks(api.item(t, filter.Id)))

	// A day later, before the job has run: reading the item brings the
	// household up to date, and nothing says since when a task waits.
	s.clock.Advance(24 * time.Hour)
	item := api.item(t, filter.Id)
	assert.Equal(t, []string{
		"Daily: today", "Stays: on_list_now", "Later: date 2026-12-08", "Deadline: deadline 2026-12-09", "Whenever: any_time",
		"A asleep: paused", "b asleep: paused",
	}, itemTasks(item))
	assert.False(t, item.MoreTasks)
	assert.NotContains(t, api.do(t, http.MethodGet, itemPath(filter.Id), "").Body.String(), "2026-12-05")
	assert.Equal(t, []string{"expired"}, s.occurrenceStates(t, oneDay.Id.String()))
}

func TestAnItemShowsAHundredTasksAtMost(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	filter := api.addItem(t, api.home(t), "Filter", "")
	asleep := api.addTask(t, withItems(t, repeatingBody(t, "Asleep", 1, "weeks", "2026-12-05", ""), filter.Id))
	require.Equal(t, http.StatusOK, api.do(t, http.MethodPost, taskPath(asleep.Id)+"/pause", "").Code)
	for i := range service.MaxItemTasks - 1 {
		api.addTask(t, naming(t, fmt.Sprintf("Task %d", i), filter.Id))
	}
	item := api.item(t, filter.Id)
	assert.Len(t, item.Tasks, 100)
	assert.False(t, item.MoreTasks)
	assert.True(t, item.Tasks[99].Paused)

	api.addTask(t, naming(t, "One more", filter.Id))
	item = api.item(t, filter.Id)
	assert.Len(t, item.Tasks, 100)
	assert.True(t, item.MoreTasks)
	assert.Equal(t, "One more", item.Tasks[99].Title, "the paused one is the one left out")
}

// A task edit that has named the item but is not committed holds it: the
// deletion waits, then takes the new link away too.
func TestAnItemDeletedDuringAnEditThatNamesIt(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	filter := api.addItem(t, api.home(t), "Filter", "")
	task := api.addTask(t, naming(t, "t"))
	var ada uuid.UUID
	require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT id FROM members`).Scan(&ada))

	rec := s.during(t, func(ctx context.Context) error {
		return postgres.NewTaskRepository().SetItems(ctx, task.Id, []uuid.UUID{filter.Id}, ada, s.clock.Now())
	}, func() *httptest.ResponseRecorder { return api.do(t, http.MethodDelete, itemPath(filter.Id), "") })
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	assert.Equal(t, 1, s.rows(t, "task_items"), "the link was made")
	assert.Zero(t, s.rows(t, "task_items WHERE deleted_at IS NULL"), "and taken away")
	assert.Empty(t, api.task(t, task.Id).Items)
}

// The other way round: the edit waits for the deletion, and is refused.
func TestAnEditThatNamesAnItemBeingDeleted(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	filter := api.addItem(t, api.home(t), "Filter", "")
	task := api.addTask(t, naming(t, "Before"))
	var ada uuid.UUID
	require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT id FROM members`).Scan(&ada))

	rec := s.during(t, func(ctx context.Context) error {
		return postgres.NewItemRepository().Delete(ctx, filter.Id, ada, s.clock.Now())
	}, func() *httptest.ResponseRecorder {
		return api.do(t, http.MethodPut, taskPath(task.Id), naming(t, "After", filter.Id))
	})
	requireRefusal(t, rec, http.StatusUnprocessableEntity, "item_not_found")
	assert.Zero(t, s.rows(t, "task_items"))
	assert.Equal(t, "Before", api.task(t, task.Id).Title)
}

// Edits naming the same items in different orders, their deletion, a count
// and the deletion of their place and of a task, all at once: none fails, so
// none deadlocks, and no current link is left to something deleted.
func TestEverythingThatHoldsItemsAtOnce(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	for round := range 25 {
		shelf := api.create(t, fmt.Sprintf("Shelf %d", round))
		var ids []uuid.UUID
		for i := range 4 {
			ids = append(ids, api.addItem(t, shelf.Id, fmt.Sprintf("Item %d", i), `,"quantity":5`).Id)
		}
		a, b := api.addTask(t, naming(t, "a", ids[0], ids[1])), api.addTask(t, naming(t, "b", ids...))
		c := api.addTask(t, naming(t, "c", ids...))
		calls := []struct {
			method, target, body string
			allowed              []int
		}{
			{http.MethodPut, taskPath(a.Id), naming(t, "a", ids[3], ids[2], ids[1], ids[0]), []int{200, 422}},
			{http.MethodPut, taskPath(b.Id), naming(t, "b", ids[0], ids[2]), []int{200, 422}},
			{http.MethodPut, taskPath(b.Id), taskBody(t, "b", "noDate", "", nil), []int{200}},
			{http.MethodDelete, taskPath(c.Id), "", []int{204}},
			{http.MethodDelete, itemPath(ids[0]), "", []int{204}},
			{http.MethodDelete, itemPath(ids[1]), "", []int{204}},
			{http.MethodPost, itemPath(ids[2]) + "/quantity-changes", `{"delta":1}`, []int{200}},
			{http.MethodDelete, "/api/v1/places/" + shelf.Id.String(), "", []int{204}},
			{http.MethodGet, itemPath(ids[2]), "", []int{200}},
		}
		start := make(chan struct{})
		answers := make([]*httptest.ResponseRecorder, len(calls))
		var wg sync.WaitGroup
		for i, call := range calls {
			wg.Go(func() {
				<-start
				answers[i] = api.do(t, call.method, call.target, call.body)
			})
		}
		close(start)
		wg.Wait()
		for i, call := range calls {
			assert.Contains(t, call.allowed, answers[i].Code, "%s %s: %s", call.method, call.target, answers[i].Body.String())
		}
		assert.Zero(t, s.linksToDeleted(t))
	}
	assert.Empty(t, s.logs.Find("handler failed"))
}

// Reading an item takes its turn in bringing the household up to date, as
// the list of tasks; an item that is not there does not wait for it.
func TestReadingAnItemWhileTheHouseholdIsBroughtUpToDate(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.RequestTimeout = 20 * time.Second
	s := newAppStack(t, cfg)
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	filter := api.addItem(t, api.home(t), "Filter", "")
	daily := api.addTask(t, withItems(t, calendarBody(t, "Daily", "2026-12-05", nil, "autoDiscard", ""), filter.Id))
	s.clock.Advance(24 * time.Hour)
	release := s.holdTask(t, daily.Id.String())
	first := make(chan *httptest.ResponseRecorder, 1)
	go func() { first <- api.do(t, http.MethodGet, "/api/v1/now", "") }()
	s.waitForALockWait(t, 1)
	requireRefusal(t, api.do(t, http.MethodGet, itemPath(filter.Id), ""), http.StatusServiceUnavailable, "unavailable")
	requireRefusal(t, api.do(t, http.MethodGet, itemPath(uuid.New()), ""), http.StatusNotFound, "item_not_found")
	release()
	require.Equal(t, http.StatusOK, (<-first).Code)
	assert.Equal(t, []string{"Daily: today"}, itemTasks(api.item(t, filter.Id)))
}

func TestAnAgentNamesItemsInTasks(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	owner := agentsAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	api := placesAPI(owner)
	filter := api.addItem(t, api.home(t), "Filter", `,"quantity":3`)
	session := agent(t, s.served(t), owner.create(t, `{"name":"writer","access":"read_write"}`).Secret)
	use := func(tool string, args map[string]any, into any) {
		t.Helper()
		isError, text := useTool(t, session, tool, args)
		require.False(t, isError, "%s: %s", tool, text)
		require.NoError(t, json.Unmarshal([]byte(text), into), text)
	}
	body := func(title string, items any) map[string]any {
		b := map[string]any{"title": title, "schedule": map[string]any{"kind": "oneOff", "when": map[string]any{"mode": "noDate"}}}
		if items != nil {
			b["item_ids"] = items
		}
		return b
	}

	var found gen.SearchResults
	use("search_things", map[string]any{"q": "filter"}, &found)
	var saved gen.SavedTask
	use("create_task", map[string]any{"body": body("Filters", []uuid.UUID{found.Results[0].Id})}, &saved)
	assert.Equal(t, []string{"Home : Filter"}, located(saved.Items))
	id := saved.Id.String()
	use("update_task", map[string]any{"taskId": id, "body": body("Change filters", nil)}, &saved)
	assert.Equal(t, []string{"Home : Filter"}, located(saved.Items))
	var task gen.TaskDetail
	use("get_task", map[string]any{"taskId": id}, &task)
	assert.Equal(t, 3, *task.Items[0].Quantity)
	var item gen.ItemDetail
	use("get_item", map[string]any{"itemId": filter.Id}, &item)
	assert.Equal(t, []string{"Change filters: any_time"}, itemTasks(item))

	isError, text := useTool(t, session, "update_task", map[string]any{"taskId": id, "body": body("x", []uuid.UUID{uuid.New()})})
	assert.True(t, isError)
	assert.JSONEq(t, `{"code":"item_not_found","message":"One of these items doesn't exist anymore. Remove it and save again."}`, text)
	use("update_task", map[string]any{"taskId": id, "body": body("Filters", []uuid.UUID{})}, &saved)
	assert.Empty(t, saved.Items)
}
