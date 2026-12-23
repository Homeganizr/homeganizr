package main

import (
	"encoding/json"
	"net/http"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// taskList reads the list of tasks and returns the titles of each part.
func (a tasksAPI) taskList(t *testing.T) (running, paused []string) {
	t.Helper()
	rec := a.do(t, http.MethodGet, "/api/v1/tasks", "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	var list gen.TaskList
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &list))
	running, paused = []string{}, []string{}
	for _, r := range list.Running {
		running = append(running, r.Title)
	}
	for _, p := range list.Paused {
		paused = append(paused, p.Title)
	}
	return running, paused
}

// Pausing, resuming and deleting through the API, on the database: a
// finished task is not paused, so it never comes back under Paused.
func TestPausingResumingAndDeletingTasks(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := tasksAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	create := func(body string) string {
		t.Helper()
		rec := api.do(t, http.MethodPost, "/api/v1/tasks", body)
		require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
		var task struct {
			ID string `json:"id"`
		}
		require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &task))
		return task.ID
	}
	finished := create(repeatingBody(t, "Filter", 1, "weeks", "2026-12-05", "2026-12-11"))
	plants := create(repeatingBody(t, "Plants", 1, "weeks", "2026-12-05", ""))

	// Done, with nothing after it before the end date: finished.
	rec := api.do(t, http.MethodPost, occurrencePath(s.openOccurrence(t, finished), "complete"), "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.JSONEq(t, `{}`, rec.Body.String())
	running, paused := api.taskList(t)
	assert.Equal(t, []string{"Plants"}, running)
	assert.Empty(t, paused)

	requireRefusal(t, api.do(t, http.MethodPost, "/api/v1/tasks/"+finished+"/pause", ""), http.StatusConflict, "task_ended")
	running, paused = api.taskList(t)
	assert.Equal(t, []string{"Plants"}, running)
	assert.Empty(t, paused, "a finished task does not come back as a paused one")

	rec = api.do(t, http.MethodPost, "/api/v1/tasks/"+plants+"/pause", "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Contains(t, rec.Body.String(), `"paused":true`)
	rec = api.do(t, http.MethodPost, "/api/v1/tasks/"+plants+"/pause", "")
	require.Equal(t, http.StatusOK, rec.Code, "pausing twice is accepted")
	running, paused = api.taskList(t)
	assert.Empty(t, running)
	assert.Equal(t, []string{"Plants"}, paused)

	// Paused past what would have been its last date, still accepted.
	s.clock.Advance(14 * 24 * time.Hour)
	rec = api.do(t, http.MethodPost, "/api/v1/tasks/"+plants+"/pause", "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())

	rec = api.do(t, http.MethodPost, "/api/v1/tasks/"+plants+"/resume", "")
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Contains(t, rec.Body.String(), `"paused":false`)
	running, paused = api.taskList(t)
	assert.Equal(t, []string{"Plants"}, running)
	assert.Empty(t, paused)

	rec = api.do(t, http.MethodDelete, "/api/v1/tasks/"+plants, "")
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	requireRefusal(t, api.do(t, http.MethodDelete, "/api/v1/tasks/"+plants, ""), http.StatusNotFound, "task_not_found")
	running, paused = api.taskList(t)
	assert.Empty(t, running)
	assert.Empty(t, paused)
}
