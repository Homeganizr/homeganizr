package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
)

// withStepTexts adds steps of the texts to a task's JSON.
func withStepTexts(t *testing.T, body string, texts ...string) string {
	t.Helper()
	var fields map[string]any
	require.NoError(t, json.Unmarshal([]byte(body), &fields))
	steps := []map[string]any{}
	for _, text := range texts {
		steps = append(steps, map[string]any{"text": text})
	}
	fields["steps"] = steps
	out, err := json.Marshal(fields)
	require.NoError(t, err)
	return string(out)
}

func stepPath(occurrence, step uuid.UUID) string {
	return "/api/v1/occurrences/" + occurrence.String() + "/steps/" + step.String()
}

// stepsIn is the steps of each task found anywhere in an answer, as
// "title: text+ text-" (+ ticked).
func stepsIn(t *testing.T, rec *httptest.ResponseRecorder) []string {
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
			if steps, ok := v["steps"].([]any); ok {
				line := fmt.Sprintf("%s:", v["title"])
				for _, s := range steps {
					step, ok := s.(map[string]any)
					require.True(t, ok)
					mark := "-"
					if step["ticked"] == true {
						mark = "+"
					}
					line += fmt.Sprintf(" %s%s", step["text"], mark)
				}
				out = append(out, line)
			}
			for _, inner := range v {
				walk(inner)
			}
		}
	}
	walk(body)
	return out
}

func (p placesAPI) tick(t *testing.T, occurrence, step uuid.UUID, ticked bool) *httptest.ResponseRecorder {
	t.Helper()
	return p.do(t, http.MethodPut, stepPath(occurrence, step), fmt.Sprintf(`{"ticked":%t}`, ticked))
}

// Every answer about a task carries its steps, ticked as its open occurrence
// has them.
func TestEveryTaskAnswerCarriesTheSteps(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	get := func(path string) []string { t.Helper(); return stepsIn(t, api.do(t, http.MethodGet, path, "")) }
	act := func(id uuid.UUID, action string) []string {
		t.Helper()
		return stepsIn(t, api.do(t, http.MethodPost, taskPath(id)+"/"+action, ""))
	}

	// The stack's day is 2026-12-05: a weekly task from the 8th is in Upcoming.
	body := withStepTexts(t, repeatingBody(t, "Sweep", 1, "weeks", "2026-12-08", ""), "  floor ", "stairs")
	created := api.do(t, http.MethodPost, "/api/v1/tasks", body)
	require.Equal(t, http.StatusCreated, created.Code, created.Body.String())
	task := decodeAs[gen.SavedTask](t, created, http.StatusCreated)
	require.NotNil(t, task.OpenOccurrenceId)
	open := *task.OpenOccurrenceId
	assert.Equal(t, []string{"Sweep: floor- stairs-"}, stepsIn(t, created))

	rec := api.tick(t, open, task.Steps[0].Id, true)
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	want := []string{"Sweep: floor+ stairs-"}
	assert.Equal(t, want, get(taskPath(task.Id)))
	assert.Equal(t, want, get("/api/v1/tasks"), "running")
	assert.Equal(t, want, get("/api/v1/upcoming"))
	assert.Equal(t, want, act(task.Id, "resume"), "running already")
	none := []string{"Sweep: floor- stairs-"}
	assert.Equal(t, none, act(task.Id, "pause"))
	assert.Equal(t, none, act(task.Id, "pause"), "paused already")
	assert.Equal(t, none, get("/api/v1/tasks"), "paused")
	assert.Nil(t, api.task(t, task.Id).OpenOccurrenceId)
	requireRefusal(t, api.tick(t, open, task.Steps[0].Id, true), http.StatusConflict, "occurrence_not_open")
	assert.Equal(t, none, act(task.Id, "resume"))

	// A one-off task on Now: done, it reads none; undone, what it had.
	mop := api.addTask(t, withStepTexts(t, taskBody(t, "Mop", "noDate", "", nil), "a", "b"))
	open = *mop.OpenOccurrenceId
	require.Equal(t, http.StatusNoContent, api.tick(t, open, mop.Steps[1].Id, true).Code)
	require.Equal(t, http.StatusNoContent, api.tick(t, open, mop.Steps[1].Id, true).Code, "ticked already")
	assert.Contains(t, get("/api/v1/now"), "Mop: a- b+")
	require.Equal(t, http.StatusOK, api.do(t, http.MethodPost, occurrencePath(open.String(), "complete"), "").Code)
	assert.Equal(t, []string{"Mop: a- b-"}, get(taskPath(mop.Id)))
	requireRefusal(t, api.tick(t, open, mop.Steps[0].Id, true), http.StatusConflict, "occurrence_not_open")
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodPost, occurrencePath(open.String(), "undo"), "").Code)
	assert.Equal(t, []string{"Mop: a- b+"}, get(taskPath(mop.Id)))

	// An edit that moves the task to another day keeps the ticks.
	moved := api.do(t, http.MethodPut, taskPath(mop.Id), taskBody(t, "Mop", "scheduledDay", "2026-12-09", nil))
	assert.Equal(t, []string{"Mop: a- b+"}, stepsIn(t, moved))
	assert.NotEqual(t, open, *decodeAs[gen.SavedTask](t, moved, http.StatusOK).OpenOccurrenceId)
	assert.Equal(t, []string{"Mop: a- b+"}, get(taskPath(mop.Id)))
	cleared := api.do(t, http.MethodPut, taskPath(mop.Id), withStepTexts(t, taskBody(t, "Mop", "scheduledDay", "2026-12-09", nil)))
	assert.Equal(t, []string{"Mop:"}, stepsIn(t, cleared))
}

func TestWhatAStepCannotBe(t *testing.T) {
	t.Parallel()
	cfg := appConfig(testHTTPConfig())
	cfg.HTTP.MaxBodyBytes = 1 << 20
	s := newAppStack(t, cfg)
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	task := api.addTask(t, withStepTexts(t, taskBody(t, "Before", "noDate", "", nil), "kept"))
	full := make([]string, service.MaxTaskSteps+1)
	for i := range full {
		full[i] = "x"
	}

	with := func(member string) string {
		return `{"title":"x","schedule":{"kind":"oneOff","when":{"mode":"noDate"}},` + member + `}`
	}
	texts := func(texts ...string) string { return withStepTexts(t, taskBody(t, "x", "noDate", "", nil), texts...) }
	for name, c := range map[string]struct {
		body   string
		status int
		code   string
	}{
		"too many":    {texts(full...), http.StatusUnprocessableEntity, "too_many_task_steps"},
		"blank":       {texts("a", "   "), http.StatusUnprocessableEntity, "invalid_task_step"},
		"too long":    {texts(strings.Repeat("é", 121)), http.StatusUnprocessableEntity, "invalid_task_step"},
		"unusable":    {texts("a\x00b"), http.StatusUnprocessableEntity, "invalid_task_step"},
		"null":        {with(`"steps":null`), http.StatusBadRequest, "invalid_request"},
		"a null step": {with(`"steps":[null]`), http.StatusBadRequest, "invalid_request"},
		"no text":     {with(`"steps":[{}]`), http.StatusBadRequest, "invalid_request"},
		"null text":   {with(`"steps":[{"text":null}]`), http.StatusBadRequest, "invalid_request"},
		"a number":    {with(`"steps":[{"text":1}]`), http.StatusBadRequest, "invalid_request"},
		"ticked sent": {with(`"steps":[{"text":"a","ticked":true}]`), http.StatusBadRequest, "invalid_request"},
		"not an id":   {with(`"steps":[{"text":"a","id":"x"}]`), http.StatusBadRequest, "invalid_request"},
	} {
		for _, rec := range []*httptest.ResponseRecorder{
			api.do(t, http.MethodPost, "/api/v1/tasks", c.body),
			api.do(t, http.MethodPut, taskPath(task.Id), c.body),
		} {
			t.Log(name)
			requireRefusal(t, rec, c.status, c.code)
		}
	}
	assert.Equal(t, task.Steps, api.task(t, task.Id).Steps)
	assert.Equal(t, 1, s.rows(t, "tasks"))

	open, step := *task.OpenOccurrenceId, task.Steps[0].Id
	for name, body := range map[string]string{"none": "", "empty": `{}`, "null": `{"ticked":null}`, "a string": `{"ticked":"yes"}`} {
		t.Log(name)
		requireRefusal(t, api.do(t, http.MethodPut, stepPath(open, step), body), http.StatusBadRequest, "invalid_request")
	}
	requireRefusal(t, api.tick(t, uuid.New(), step, true), http.StatusNotFound, "occurrence_not_found")
	requireRefusal(t, api.tick(t, open, uuid.New(), true), http.StatusNotFound, "occurrence_not_found")
	other := api.addTask(t, withStepTexts(t, taskBody(t, "Other", "noDate", "", nil), "x"))
	requireRefusal(t, api.tick(t, open, other.Steps[0].Id, true), http.StatusNotFound, "occurrence_not_found")
	assert.Zero(t, s.rows(t, "step_ticks"))
	require.Equal(t, http.StatusNoContent, api.do(t, http.MethodDelete, taskPath(task.Id), "").Code)
	requireRefusal(t, api.tick(t, open, step, true), http.StatusNotFound, "occurrence_not_found")
	assert.Equal(t, 1, s.rows(t, "task_steps WHERE deleted_at IS NOT NULL"))
}

// A tick waits for the change that holds its task, then is judged on what that
// change left.
func TestATickDuringAChangeOfItsTask(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	api := placesAPI{s, s.createHousehold(t, "ada@example.com", "en")}
	var ada uuid.UUID
	require.NoError(t, s.owner.QueryRow(t.Context(), `SELECT id FROM members`).Scan(&ada))

	for name, c := range map[string]struct {
		change func(ctx context.Context, task, occurrence uuid.UUID) error
		status int
		code   string
	}{
		"the step is taken away": {func(ctx context.Context, task, _ uuid.UUID) error {
			return postgres.NewTaskRepository().SetSteps(ctx, task, nil, ada, s.clock.Now())
		}, http.StatusNotFound, "occurrence_not_found"},
		"the occurrence is done": {func(ctx context.Context, _, occurrence uuid.UUID) error {
			return postgres.NewOccurrenceRepository().Close(ctx, occurrence, store.Action{
				State: schedule.Done, On: schedule.Date{Year: 2026, Month: 12, Day: 5}, By: &ada, At: s.clock.Now(),
			})
		}, http.StatusConflict, "occurrence_not_open"},
		"the task is deleted": {func(ctx context.Context, task, _ uuid.UUID) error {
			return postgres.NewTaskRepository().Delete(ctx, task, ada, s.clock.Now())
		}, http.StatusNotFound, "occurrence_not_found"},
	} {
		t.Log(name)
		task := api.addTask(t, withStepTexts(t, taskBody(t, name, "noDate", "", nil), "a"))
		rec := s.during(t, func(ctx context.Context) error {
			if _, err := postgres.NewTaskRepository().GetForUpdate(ctx, task.Id); err != nil {
				return err
			}
			return c.change(ctx, task.Id, *task.OpenOccurrenceId)
		}, func() *httptest.ResponseRecorder {
			return api.tick(t, *task.OpenOccurrenceId, task.Steps[0].Id, true)
		})
		requireRefusal(t, rec, c.status, c.code)
	}
	assert.Zero(t, s.rows(t, "step_ticks"))
}

func TestAnAgentWorksWithSteps(t *testing.T) {
	t.Parallel()
	s := newAppStack(t, appConfig(testHTTPConfig()))
	cookie := s.createHousehold(t, "ada@example.com", "en")
	session := agent(t, s.served(t), agentsAPI{s, cookie}.create(t, `{"name":"writer","access":"read_write"}`).Secret)
	task := func(tool string, args map[string]any) gen.TaskDetail {
		t.Helper()
		failed, text := useTool(t, session, tool, args)
		require.False(t, failed, "%s: %s", tool, text)
		var out gen.TaskDetail
		require.NoError(t, json.Unmarshal([]byte(text), &out), text)
		return out
	}
	body := map[string]any{"title": "Oil", "schedule": map[string]any{"kind": "oneOff", "when": map[string]any{"mode": "noDate"}},
		"steps": []map[string]any{{"text": "Drain"}}}
	created := task("create_task", map[string]any{"body": body})
	require.Len(t, created.Steps, 1)
	require.NotNil(t, created.OpenOccurrenceId)
	tick := map[string]any{"occurrenceId": *created.OpenOccurrenceId, "stepId": created.Steps[0].Id, "body": map[string]any{"ticked": true}}
	failed, text := useTool(t, session, "set_step_ticked", tick)
	require.False(t, failed, text)
	assert.True(t, task("get_task", map[string]any{"taskId": created.Id}).Steps[0].Ticked)

	tick["stepId"] = uuid.New()
	assert.Equal(t, "occurrence_not_found", toolCode(t, session, "set_step_ticked", tick))
	body["steps"] = []map[string]any{{"text": " "}}
	assert.Equal(t, "invalid_task_step", toolCode(t, session, "update_task", map[string]any{"taskId": created.Id, "body": body}))
}
