package mcp

import (
	"context"
	"encoding/json"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	sdk "github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api"
	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// fakeTasks is a household's tasks in memory, behind the task service's
// interface; it refuses what the service would.
type fakeTasks struct {
	tasks map[uuid.UUID]store.Task
	// open is each open occurrence's task; done each closed one's.
	open, done map[uuid.UUID]uuid.UUID
	// history is each task's recent completions, newest first.
	history map[uuid.UUID][]store.TaskCompletion
}

func newFakeTasks() *fakeTasks {
	return &fakeTasks{tasks: map[uuid.UUID]store.Task{}, open: map[uuid.UUID]uuid.UUID{}, done: map[uuid.UUID]uuid.UUID{}, history: map[uuid.UUID][]store.TaskCompletion{}}
}

func (f *fakeTasks) GetNow(context.Context) (service.Now, error) {
	now := service.Now{Today: schedule.Date{Year: 2026, Month: 12, Day: 6}, DueToday: []store.NowOccurrence{}, StillOpen: []store.NowOccurrence{}}
	for occ, task := range f.open {
		now.AnyTime = append(now.AnyTime, store.NowOccurrence{ID: occ, Task: f.tasks[task]})
	}
	return now, nil
}

func (f *fakeTasks) GetUpcoming(context.Context) (service.Upcoming, error) {
	return service.Upcoming{
		Today: schedule.Date{Year: 2026, Month: 12, Day: 6}, From: schedule.Date{Year: 2026, Month: 12, Day: 7},
		To: schedule.Date{Year: 2027, Month: 1, Day: 10}, Days: []service.UpcomingDay{},
	}, nil
}

func (f *fakeTasks) Get(_ context.Context, id uuid.UUID) (service.TaskDetail, error) {
	t, ok := f.tasks[id]
	if !ok {
		return service.TaskDetail{}, service.ErrTaskNotFound
	}
	return service.TaskDetail{Task: t, DoneBefore: f.history[id]}, nil
}

func (f *fakeTasks) Create(_ context.Context, in service.TaskInput) (service.SavedTask, error) {
	if in.Title == "" {
		return service.SavedTask{}, service.ErrTitleBlank
	}
	if in.Schedule.Kind == schedule.CalendarKind && in.Schedule.Calendar.Every > 1 {
		// What the engine would refuse, standing in for any refusal of the
		// schedule.
		return service.SavedTask{}, &schedule.ValidationError{Field: "calendar.every", Reason: schedule.EveryOutOfRange}
	}
	// The fake's today is 2026-12-06; the schedule rules are the engine's.
	resolved, err := schedule.ResolveNewSchedule(in.Schedule, schedule.Date{Year: 2026, Month: 12, Day: 6})
	if err != nil {
		return service.SavedTask{}, err
	}
	in.Schedule = resolved
	t := store.Task{ID: uuid.New(), Title: in.Title, Notes: in.Notes, Schedule: in.Schedule, AssigneeID: in.AssigneeID, Places: fakePlacesOf(in.PlaceIDs), Steps: fakeStepsOf(in.Steps)}
	f.tasks[t.ID] = t
	f.open[uuid.New()] = t.ID
	saved := service.SavedTask{Task: t}
	if in.Schedule.Kind == schedule.OneOffKind && in.Schedule.OneOff.Mode == schedule.ScheduledDay {
		saved.ShowsOnNowFrom = in.Schedule.OneOff.Date // its day is ahead, in these tests
	}
	return saved, nil
}

func (f *fakeTasks) Update(_ context.Context, id uuid.UUID, in service.TaskInput) (service.SavedTask, error) {
	t, ok := f.tasks[id]
	if !ok {
		return service.SavedTask{}, service.ErrTaskNotFound
	}
	t.Title, t.Notes, t.Schedule = in.Title, in.Notes, in.Schedule
	if in.PlaceIDs != nil {
		t.Places = fakePlacesOf(in.PlaceIDs)
	}
	if in.Steps != nil {
		t.Steps = fakeStepsOf(in.Steps)
	}
	f.tasks[id] = t
	return service.SavedTask{Task: t}, nil
}

// fakePlacesOf is places as sent, each a room.
func fakePlacesOf(ids *[]uuid.UUID) []store.TaskPlace {
	var out []store.TaskPlace
	if ids != nil {
		for _, id := range *ids {
			out = append(out, store.TaskPlace{ID: id, Name: "Room", RoomID: id})
		}
	}
	return out
}

// fakeStepsOf is steps as sent, a step without an id given one.
func fakeStepsOf(sent *[]service.StepInput) []store.TaskStep {
	var out []store.TaskStep
	if sent != nil {
		for _, in := range *sent {
			step := store.TaskStep{ID: uuid.New(), Text: in.Text}
			if in.ID != nil {
				step.ID = *in.ID
			}
			out = append(out, step)
		}
	}
	return out
}

func (f *fakeTasks) SetStepTicked(_ context.Context, occ, step uuid.UUID, ticked bool) error {
	task, ok := f.open[occ]
	if !ok {
		if _, closed := f.done[occ]; closed {
			return service.ErrOccurrenceNotOpen
		}
		return service.ErrOccurrenceNotFound
	}
	for i, s := range f.tasks[task].Steps {
		if s.ID == step {
			f.tasks[task].Steps[i].Ticked = ticked
			return nil
		}
	}
	return service.ErrOccurrenceNotFound
}

// fakeNext is the next date the fake gives a repeating task.
var fakeNext = schedule.Date{Year: 2026, Month: 12, Day: 13}

var fakeNextID = uuid.MustParse("0192f3a0-0000-7000-8000-00000000000a")

func (f *fakeTasks) Complete(_ context.Context, occ uuid.UUID) (service.Following, error) {
	task, ok := f.open[occ]
	if !ok {
		if _, closed := f.done[occ]; closed {
			return service.Following{}, service.ErrOccurrenceNotOpen
		}
		return service.Following{}, service.ErrOccurrenceNotFound
	}
	delete(f.open, occ)
	f.done[occ] = task
	if f.tasks[task].Schedule.Kind == schedule.AfterCompletionKind {
		return service.Following{ID: fakeNextID, Date: fakeNext}, nil
	}
	return service.Following{}, nil
}

func (f *fakeTasks) Discard(ctx context.Context, occ uuid.UUID) (service.Following, error) {
	return f.Complete(ctx, occ)
}

func (f *fakeTasks) Undo(_ context.Context, occ uuid.UUID) error {
	task, ok := f.done[occ]
	if !ok {
		return service.ErrCannotUndo
	}
	delete(f.done, occ)
	f.open[occ] = task
	return nil
}

func (f *fakeTasks) ListTasks(context.Context) (service.TaskList, error) {
	list := service.TaskList{Today: schedule.Date{Year: 2026, Month: 12, Day: 6}, Running: []service.RunningTask{}, Paused: []store.ListedTask{}}
	running := map[uuid.UUID]bool{}
	for _, task := range f.open {
		running[task] = true
		list.Running = append(list.Running, service.RunningTask{ListedTask: store.ListedTask{Task: f.tasks[task]}, Next: service.NextAnyTime})
	}
	for id, t := range f.tasks {
		if t.Paused && !running[id] {
			list.Paused = append(list.Paused, store.ListedTask{Task: t})
		}
	}
	return list, nil
}

func (f *fakeTasks) Pause(_ context.Context, id uuid.UUID) (service.SavedTask, error) {
	t, ok := f.tasks[id]
	if !ok {
		return service.SavedTask{}, service.ErrTaskNotFound
	}
	if !t.Schedule.Kind.Repeating() {
		return service.SavedTask{}, service.ErrTaskNotRepeating
	}
	for occ, task := range f.open {
		if task == id {
			delete(f.open, occ)
		}
	}
	t.Paused = true
	f.tasks[id] = t
	return service.SavedTask{Task: t}, nil
}

func (f *fakeTasks) Resume(_ context.Context, id uuid.UUID) (service.SavedTask, error) {
	t, ok := f.tasks[id]
	if !ok {
		return service.SavedTask{}, service.ErrTaskNotFound
	}
	if t.Paused {
		t.Paused = false
		f.tasks[id] = t
		f.open[uuid.New()] = id
	}
	return service.SavedTask{Task: t}, nil
}

func (f *fakeTasks) Delete(_ context.Context, id uuid.UUID) error {
	if _, ok := f.tasks[id]; !ok {
		return service.ErrTaskNotFound
	}
	delete(f.tasks, id)
	return nil
}

// newNow reads Now through the tool and returns each entry's occurrence and
// task ids.
func newNow(t *testing.T, call func(string, map[string]any) *sdk.CallToolResult) map[string]string {
	t.Helper()
	res := call("get_now", map[string]any{})
	require.False(t, res.IsError, "%+v", res.Content)
	c, ok := res.Content[0].(*sdk.TextContent)
	require.True(t, ok)
	var now struct {
		AnyTime []struct {
			OccurrenceID string `json:"occurrence_id"`
			TaskID       string `json:"task_id"`
		} `json:"any_time"`
	}
	require.NoError(t, json.Unmarshal([]byte(c.Text), &now))
	out := map[string]string{}
	for _, e := range now.AnyTime {
		out[e.OccurrenceID] = e.TaskID
	}
	return out
}

type fakeMembers struct{ members []service.ListedMember }

func (f fakeMembers) List(context.Context) ([]service.ListedMember, error) { return f.members, nil }

// The task tools call the same service as the HTTP operations, as the
// member the request is identified as.
func TestTaskToolsCallTheTaskService(t *testing.T) {
	id := auth.Identity{MemberID: uuid.New(), Language: "en"}
	tasks := newFakeTasks()
	sam := store.Member{ID: id.MemberID, Name: "Sam", Colour: "lime"}
	h, err := api.NewHandler(handler.New(stubHealth{}, nil, nil, nil).WithTasks(tasks).WithMembers(fakeMembers{[]service.ListedMember{{Member: sam}}}), api.PipelineConfig{
		MaxBodyBytes: 1 << 20, Authenticator: oneMember{id: id}, Carriers: []api.Carrier{everyRequest{}},
	})
	require.NoError(t, err)
	srv, err := New(Config{API: h, Logger: logtest.Discard()})
	require.NoError(t, err)
	ts := httptest.NewServer(srv.Handler())
	t.Cleanup(ts.Close)
	session, err := sdk.NewClient(&sdk.Implementation{Name: "t", Version: "0"}, nil).
		Connect(t.Context(), &sdk.StreamableClientTransport{Endpoint: ts.URL}, nil)
	require.NoError(t, err)
	t.Cleanup(func() { _ = session.Close() })

	call := func(name string, args map[string]any) *sdk.CallToolResult {
		t.Helper()
		res, err := session.CallTool(t.Context(), &sdk.CallToolParams{Name: name, Arguments: args})
		require.NoError(t, err)
		return res
	}
	text := func(res *sdk.CallToolResult) []byte {
		t.Helper()
		require.NotEmpty(t, res.Content)
		c, ok := res.Content[0].(*sdk.TextContent)
		require.True(t, ok)
		return []byte(c.Text)
	}
	whenever := map[string]any{"kind": "oneOff", "when": map[string]any{"mode": "noDate"}}

	res := call("list_members", map[string]any{})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.JSONEq(t, `[{"id":"`+sam.ID.String()+`","name":"Sam","colour":"lime","owner":false}]`, string(text(res)))

	res = call("create_task", map[string]any{"body": map[string]any{"title": "Water the plants", "notes": "Twice", "schedule": whenever}})
	require.False(t, res.IsError, "%+v", res.Content)
	var task struct {
		ID    string `json:"id"`
		Title string `json:"title"`
		Notes string `json:"notes"`
	}
	require.NoError(t, json.Unmarshal(text(res), &task))
	assert.Equal(t, "Water the plants", task.Title)
	assert.Equal(t, "Twice", task.Notes)

	res = call("get_task", map[string]any{"taskId": task.ID})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), `"Water the plants"`)

	res = call("update_task", map[string]any{"taskId": task.ID, "body": map[string]any{"title": "Water the ferns", "schedule": whenever}})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), `"Water the ferns"`)
	assert.NotContains(t, string(text(res)), `"notes"`, "a field left out is emptied")
	assert.NotContains(t, string(text(res)), `"shows_on_now_from"`, "on Now today: nothing said")

	// The places go to the service in their order; left out, they are kept.
	first, second := uuid.NewString(), uuid.NewString()
	at := func(id string) string { return `{"id":"` + id + `","name":"Room","room_id":"` + id + `"}` }
	places := `"places":[` + at(second) + `,` + at(first) + `]`
	res = call("create_task", map[string]any{"body": map[string]any{"title": "Sweep", "schedule": whenever, "place_ids": []string{second, first}}})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), places)
	var swept struct {
		ID string `json:"id"`
	}
	require.NoError(t, json.Unmarshal(text(res), &swept))
	for _, tool := range []struct {
		name string
		args map[string]any
		want string
	}{
		{"update_task", map[string]any{"taskId": swept.ID, "body": map[string]any{"title": "Sweep", "schedule": whenever}}, places},
		{"get_task", map[string]any{"taskId": swept.ID}, places},
		{"update_task", map[string]any{"taskId": swept.ID, "body": map[string]any{"title": "Sweep", "schedule": whenever, "place_ids": []string{}}}, `"places":[]`},
	} {
		res = call(tool.name, tool.args)
		require.False(t, res.IsError, "%+v", res.Content)
		assert.Contains(t, string(text(res)), tool.want, tool.name)
	}
	res = call("delete_task", map[string]any{"taskId": swept.ID})
	require.False(t, res.IsError, "%+v", res.Content)

	// The steps go to the service in their order, are ticked by their ids and
	// are kept when left out.
	res = call("create_task", map[string]any{"body": map[string]any{"title": "Clean", "schedule": whenever,
		"steps": []map[string]any{{"text": "Wipe"}, {"text": "Sweep"}}}})
	require.False(t, res.IsError, "%+v", res.Content)
	var cleaned struct {
		ID    string `json:"id"`
		Steps []struct {
			ID   string `json:"id"`
			Text string `json:"text"`
		} `json:"steps"`
	}
	require.NoError(t, json.Unmarshal(text(res), &cleaned))
	require.Len(t, cleaned.Steps, 2)
	assert.Equal(t, "Wipe", cleaned.Steps[0].Text)
	cleanedID := uuid.MustParse(cleaned.ID)
	var cleanedOpen string
	for occ, of := range tasks.open {
		if of == cleanedID {
			cleanedOpen = occ.String()
		}
	}
	tick := func(step string) *sdk.CallToolResult {
		return call("set_step_ticked", map[string]any{"occurrenceId": cleanedOpen, "stepId": step, "body": map[string]any{"ticked": true}})
	}
	res = tick(cleaned.Steps[1].ID)
	require.False(t, res.IsError, "%+v", res.Content)
	res = tick(uuid.NewString())
	assert.True(t, res.IsError)
	assert.Contains(t, string(text(res)), `"occurrence_not_found"`)
	ticked := `"steps":[{"id":"` + cleaned.Steps[0].ID + `","text":"Wipe","ticked":false},{"id":"` + cleaned.Steps[1].ID + `","text":"Sweep","ticked":true}]`
	res = call("update_task", map[string]any{"taskId": cleaned.ID, "body": map[string]any{"title": "Clean", "schedule": whenever}})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), ticked)
	res = call("get_task", map[string]any{"taskId": cleaned.ID})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), ticked)
	res = call("update_task", map[string]any{"taskId": cleaned.ID, "body": map[string]any{"title": "Clean", "schedule": whenever, "steps": []any{}}})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), `"steps":[]`)
	res = call("delete_task", map[string]any{"taskId": cleaned.ID})
	require.False(t, res.IsError, "%+v", res.Content)
	delete(tasks.open, uuid.MustParse(cleanedOpen))

	res = call("get_now", map[string]any{})
	require.False(t, res.IsError, "%+v", res.Content)
	var now struct {
		Today   string `json:"today"`
		AnyTime []struct {
			OccurrenceID string `json:"occurrence_id"`
			TaskID       string `json:"task_id"`
		} `json:"any_time"`
	}
	require.NoError(t, json.Unmarshal(text(res), &now))
	assert.Equal(t, "2026-12-06", now.Today)
	require.Len(t, now.AnyTime, 1)
	assert.Equal(t, task.ID, now.AnyTime[0].TaskID)
	occ := now.AnyTime[0].OccurrenceID

	res = call("get_upcoming", map[string]any{})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.JSONEq(t, `{"today":"2026-12-06","from":"2026-12-07","to":"2027-01-10","tasks":[],"days":[]}`, string(text(res)))

	res = call("complete_occurrence", map[string]any{"occurrenceId": occ})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.JSONEq(t, `{}`, string(text(res)), "nothing follows a one-off task, and nothing is said of the one closed")
	res = call("complete_occurrence", map[string]any{"occurrenceId": occ})
	assert.True(t, res.IsError)
	assert.Contains(t, string(text(res)), `"occurrence_not_open"`)
	res = call("undo_occurrence", map[string]any{"occurrenceId": occ})
	require.False(t, res.IsError, "%+v", res.Content)
	res = call("undo_occurrence", map[string]any{"occurrenceId": occ})
	assert.True(t, res.IsError)
	assert.JSONEq(t, `{"code":"cannot_undo","message":"That can't be undone anymore."}`, string(text(res)))
	res = call("discard_occurrence", map[string]any{"occurrenceId": occ})
	require.False(t, res.IsError, "%+v", res.Content)

	// A task whose day is ahead says from which day it shows on Now.
	res = call("create_task", map[string]any{"body": map[string]any{"title": "Post the letter",
		"schedule": map[string]any{"kind": "oneOff", "when": map[string]any{"mode": "scheduledDay", "date": "2026-12-14"}}}})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), `"shows_on_now_from":"2026-12-14"`)
	var later struct {
		ID string `json:"id"`
	}
	require.NoError(t, json.Unmarshal(text(res), &later))
	res = call("get_task", map[string]any{"taskId": later.ID})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.NotContains(t, string(text(res)), `"shows_on_now_from"`, "reading a task says nothing of it")

	// A task that repeats after completion: the agent is told the next date.
	monthly := map[string]any{"kind": "afterCompletion", "every": 1, "unit": "months", "firstDue": "2026-12-06", "end": "2027-12-06"}
	res = call("create_task", map[string]any{"body": map[string]any{"title": "Change the filter", "schedule": monthly}})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), `"schedule":{"end":"2027-12-06","every":1,"firstDue":"2026-12-06","kind":"afterCompletion","unit":"months"}`)
	var created struct {
		ID string `json:"id"`
	}
	require.NoError(t, json.Unmarshal(text(res), &created))
	var repeating string
	for o, of := range newNow(t, call) {
		if of == created.ID {
			repeating = o
		}
	}
	require.NotEmpty(t, repeating)
	res = call("discard_occurrence", map[string]any{"occurrenceId": repeating})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.JSONEq(t, `{"next_date":"2026-12-13","next_occurrence_id":"`+fakeNextID.String()+`"}`, string(text(res)))
	// A new task can start from the day it was last done; the answer holds
	// only the stored first due date.
	res = call("create_task", map[string]any{"body": map[string]any{"title": "Descale",
		"schedule": map[string]any{"kind": "afterCompletion", "every": 2, "unit": "days", "lastDone": "2026-12-05"}}})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), `"firstDue":"2026-12-07"`)
	assert.NotContains(t, string(text(res)), "lastDone")
	var descale struct {
		ID string `json:"id"`
	}
	require.NoError(t, json.Unmarshal(text(res), &descale))
	res = call("create_task", map[string]any{"body": map[string]any{"title": "Descale",
		"schedule": map[string]any{"kind": "afterCompletion", "every": 2, "unit": "days", "lastDone": "2026-12-06"}}})
	assert.True(t, res.IsError)
	assert.Contains(t, string(text(res)), `"invalid_schedule"`)
	assert.Contains(t, string(text(res)), `"field":"afterCompletion.lastDone"`)
	// Reading a task lists the days it was done before, newest first.
	kim := uuid.New()
	descaleID, err := uuid.Parse(descale.ID)
	require.NoError(t, err)
	tasks.history[descaleID] = []store.TaskCompletion{
		{Date: schedule.Date{Year: 2026, Month: 12, Day: 5}, MemberID: &kim},
		{Date: schedule.Date{Year: 2026, Month: 12, Day: 1}},
	}
	res = call("get_task", map[string]any{"taskId": descale.ID})
	require.False(t, res.IsError, "%+v", res.Content)
	var read struct {
		DoneBefore []map[string]string `json:"done_before"`
	}
	require.NoError(t, json.Unmarshal(text(res), &read))
	assert.Equal(t, []map[string]string{{"date": "2026-12-05", "member_id": kim.String()}, {"date": "2026-12-01"}}, read.DoneBefore)
	// Pausing and resuming, and the list of tasks.
	res = call("pause_task", map[string]any{"taskId": created.ID})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), `"paused":true`)
	res = call("list_tasks", map[string]any{})
	require.False(t, res.IsError, "%+v", res.Content)
	var list struct {
		Today   string `json:"today"`
		Running []struct {
			ID   string `json:"id"`
			Next string `json:"next"`
		} `json:"running"`
		Paused []struct {
			ID string `json:"id"`
		} `json:"paused"`
	}
	require.NoError(t, json.Unmarshal(text(res), &list))
	assert.Equal(t, "2026-12-06", list.Today)
	require.Len(t, list.Paused, 1)
	assert.Equal(t, created.ID, list.Paused[0].ID)
	assert.NotContains(t, string(text(res)), `"paused_at"`, "nothing about when it was paused")
	res = call("resume_task", map[string]any{"taskId": created.ID})
	require.False(t, res.IsError, "%+v", res.Content)
	assert.Contains(t, string(text(res)), `"paused":false`)
	res = call("pause_task", map[string]any{"taskId": later.ID})
	assert.True(t, res.IsError, "a one-off task cannot be paused")
	assert.Contains(t, string(text(res)), `"task_not_repeating"`)
	// Deleting: the task leaves every list at once.
	res = call("delete_task", map[string]any{"taskId": created.ID})
	require.False(t, res.IsError, "%+v", res.Content)
	res = call("get_task", map[string]any{"taskId": created.ID})
	assert.True(t, res.IsError, "a deleted task is gone")
	assert.Contains(t, string(text(res)), `"task_not_found"`)

	res = call("create_task", map[string]any{"body": map[string]any{"title": "x", "schedule": map[string]any{
		"kind": "calendar", "from": "2026-12-06", "rule": map[string]any{"pattern": "interval", "every": 2, "unit": "days"},
	}}})
	assert.True(t, res.IsError, "the service's refusal of a schedule is an error result")
	assert.Contains(t, string(text(res)), `"invalid_schedule"`, "with the contract's code")

	// Refusals are error results with the contract's code.
	res = call("get_task", map[string]any{"taskId": uuid.NewString()})
	assert.True(t, res.IsError)
	assert.Contains(t, string(text(res)), `"task_not_found"`)
	res = call("discard_occurrence", map[string]any{"occurrenceId": uuid.NewString()})
	assert.True(t, res.IsError)
	assert.Contains(t, string(text(res)), `"occurrence_not_found"`)
	res = call("create_task", map[string]any{"body": map[string]any{"title": "x", "schedule": map[string]any{"kind": "oneOff", "when": map[string]any{"mode": "someday"}}}})
	assert.True(t, res.IsError, "the contract refuses an unknown mode, over MCP as over HTTP")
	res = call("create_task", map[string]any{"body": map[string]any{"title": "x", "schedule": whenever, "colour": "red"}})
	assert.True(t, res.IsError, "an unknown property is refused, as over HTTP")
}
