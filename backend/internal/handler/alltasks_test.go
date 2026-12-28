package handler_test

import (
	"encoding/json"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func TestTaskListAnswer(t *testing.T) {
	ctx, logs := logtest.Context(t, t.Context())
	noDate := schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}
	at, err := schedule.NewTimeOfDay(8, 30)
	require.NoError(t, err)
	member := store.Member{ID: uuid.New(), Name: "Kim", Colour: "lime"}
	room := uuid.New()
	places := []store.TaskPlace{{ID: uuid.New(), Name: "Top shelf", RoomID: room}, {ID: room, Name: "Kitchen", RoomID: room}}
	ids := make([]uuid.UUID, 6)
	for i := range ids {
		ids[i] = uuid.New()
	}
	// Every kind of next, each given a date by the service: only date and
	// deadline send it.
	date := schedule.Date{Year: 2026, Month: 12, Day: 9}
	running := func(i int, next service.Next) service.RunningTask {
		return service.RunningTask{ListedTask: store.ListedTask{Task: store.Task{ID: ids[i], Title: "t", Schedule: noDate}}, Next: next, Date: date}
	}
	first := running(0, service.NextToday)
	first.Task.TimeOfDay = at
	first.Assignee, first.Task.Places = &member, places
	list := service.TaskList{
		Today: schedule.Date{Year: 2026, Month: 12, Day: 6},
		Running: []service.RunningTask{
			first, running(1, service.NextOnListNow), running(2, service.NextDate),
			running(3, service.NextDeadline), running(4, service.NextAnyTime),
		},
		Paused: []store.ListedTask{{
			Task:     store.Task{ID: ids[5], Title: "p", Schedule: noDate, TimeOfDay: at, Paused: true, Places: places},
			Assignee: &member,
		}},
	}

	resp, err := tasksHandler(stubTasks{list: list}).ListTasks(ctx, gen.ListTasksRequestObject{})
	require.NoError(t, err)
	assert.IsType(t, gen.ListTasks200JSONResponse{}, resp)
	raw, err := json.Marshal(resp)
	require.NoError(t, err)
	sch := `{"kind":"oneOff","when":{"mode":"noDate"}}`
	who := `"assignee":{"id":"` + member.ID.String() + `","name":"Kim","colour":"lime"},"places":[{"id":"` + places[0].ID.String() + `","name":"Top shelf","room_id":"` + room.String() + `"},` +
		`{"id":"` + room.String() + `","name":"Kitchen","room_id":"` + room.String() + `"}]`
	row := func(i int, rest string) string {
		return `{"id":"` + ids[i].String() + `","title":"t","schedule":` + sch + `,` + rest + `}`
	}
	assert.JSONEq(t, `{"today":"2026-12-06","running":[
		`+row(0, `"next":"today","time_of_day":"08:30","steps":[],`+who)+`,
		`+row(1, `"next":"on_list_now","places":[],"steps":[]`)+`,
		`+row(2, `"next":"date","next_date":"2026-12-09","places":[],"steps":[]`)+`,
		`+row(3, `"next":"deadline","next_date":"2026-12-09","places":[],"steps":[]`)+`,
		`+row(4, `"next":"any_time","places":[],"steps":[]`)+`
	],"paused":[{"id":"`+ids[5].String()+`","title":"p","schedule":`+sch+`,"steps":[],`+who+`}]}`, string(raw),
		"next_date only with date and deadline; a paused row has no time, and nothing says when or by whom it was paused")

	empty, err := tasksHandler(stubTasks{}).ListTasks(ctx, gen.ListTasksRequestObject{})
	require.NoError(t, err)
	raw, err = json.Marshal(empty)
	require.NoError(t, err)
	var lists struct{ Running, Paused json.RawMessage }
	require.NoError(t, json.Unmarshal(raw, &lists))
	assert.JSONEq(t, `[]`, string(lists.Running), "no tasks is [], not null")
	assert.JSONEq(t, `[]`, string(lists.Paused))
	assert.NotContains(t, logs.Text(), "Kitchen")
}

func TestPauseResumeAndDeleteAnswers(t *testing.T) {
	ctx, logs := logtest.Context(t, t.Context())
	weekly := schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
		Interval: schedule.Interval{Every: 1, Unit: schedule.Weeks}, FirstDue: schedule.Date{Year: 2026, Month: 12, Day: 9},
	}}
	task := store.Task{ID: uuid.New(), Title: "Plants", Schedule: weekly, Paused: true}
	sch := `{"kind":"afterCompletion","every":1,"unit":"weeks","firstDue":"2026-12-09"}`

	t.Run("pause", func(t *testing.T) {
		resp, err := tasksHandler(stubTasks{task: task}).PauseTask(ctx, gen.PauseTaskRequestObject{TaskId: task.ID})
		require.NoError(t, err)
		assert.IsType(t, gen.PauseTask200JSONResponse{}, resp)
		raw, err := json.Marshal(resp)
		require.NoError(t, err)
		assert.JSONEq(t, `{"id":"`+task.ID.String()+`","title":"Plants","schedule":`+sch+`,"miss_policy":"staysUntilHandled","paused":true,"items":[],"places":[],"steps":[]}`, string(raw))
	})
	t.Run("resume", func(t *testing.T) {
		running := task
		running.Paused = false
		from := schedule.Date{Year: 2026, Month: 12, Day: 10}
		resp, err := tasksHandler(stubTasks{task: running, from: from}).ResumeTask(ctx, gen.ResumeTaskRequestObject{TaskId: task.ID})
		require.NoError(t, err)
		assert.IsType(t, gen.ResumeTask200JSONResponse{}, resp)
		raw, err := json.Marshal(resp)
		require.NoError(t, err)
		assert.JSONEq(t, `{"id":"`+task.ID.String()+`","title":"Plants","schedule":`+sch+`,"miss_policy":"staysUntilHandled","paused":false,"items":[],"places":[],"steps":[],
			"shows_on_now_from":"2026-12-10"}`, string(raw))
	})
	t.Run("delete", func(t *testing.T) {
		resp, err := tasksHandler(stubTasks{}).DeleteTask(ctx, gen.DeleteTaskRequestObject{TaskId: task.ID})
		require.NoError(t, err)
		assert.Equal(t, gen.DeleteTask204Response{}, resp)
	})

	list := func(h *handler.Handler) (any, error) { return h.ListTasks(ctx, gen.ListTasksRequestObject{}) }
	pause := func(h *handler.Handler) (any, error) {
		return h.PauseTask(ctx, gen.PauseTaskRequestObject{TaskId: task.ID})
	}
	resume := func(h *handler.Handler) (any, error) {
		return h.ResumeTask(ctx, gen.ResumeTaskRequestObject{TaskId: task.ID})
	}
	del := func(h *handler.Handler) (any, error) {
		return h.DeleteTask(ctx, gen.DeleteTaskRequestObject{TaskId: task.ID})
	}

	// Every refusal: its type, code and translated message.
	for name, c := range map[string]struct {
		err  error
		call func(h *handler.Handler) (any, error)
		want any
		code string
		msg  i18n.MessageID
	}{
		"list busy":        {service.ErrTasksBusy, list, gen.ListTasks503JSONResponse{}, "unavailable", i18n.ErrorNowBusy},
		"pause not found":  {service.ErrTaskNotFound, pause, gen.PauseTask404JSONResponse{}, "task_not_found", i18n.ErrorTaskNotFound},
		"pause one-off":    {service.ErrTaskNotRepeating, pause, gen.PauseTask422JSONResponse{}, "task_not_repeating", i18n.ErrorTaskNotRepeating},
		"pause ended":      {service.ErrTaskEnded, pause, gen.PauseTask409JSONResponse{}, "task_ended", i18n.ErrorTaskEnded},
		"pause too many":   {service.ErrTooManyPaused, pause, gen.PauseTask409JSONResponse{}, "too_many_paused_tasks", i18n.ErrorTooManyPausedTasks},
		"pause busy":       {service.ErrTasksBusy, pause, gen.PauseTask503JSONResponse{}, "unavailable", i18n.ErrorTasksBusy},
		"resume not found": {service.ErrTaskNotFound, resume, gen.ResumeTask404JSONResponse{}, "task_not_found", i18n.ErrorTaskNotFound},
		"resume one-off":   {service.ErrTaskNotRepeating, resume, gen.ResumeTask422JSONResponse{}, "task_not_repeating", i18n.ErrorTaskNotRepeating},
		"resume ended":     {service.ErrTaskEnded, resume, gen.ResumeTask409JSONResponse{}, "task_ended", i18n.ErrorTaskEnded},
		"resume too many":  {service.ErrTooManyTasks, resume, gen.ResumeTask409JSONResponse{}, "too_many_tasks", i18n.ErrorTooManyTasks},
		"resume busy":      {service.ErrTasksBusy, resume, gen.ResumeTask503JSONResponse{}, "unavailable", i18n.ErrorTasksBusy},
		"delete not found": {service.ErrTaskNotFound, del, gen.DeleteTask404JSONResponse{}, "task_not_found", i18n.ErrorTaskNotFound},
		"delete busy":      {service.ErrTasksBusy, del, gen.DeleteTask503JSONResponse{}, "unavailable", i18n.ErrorTasksBusy},
	} {
		t.Run(name, func(t *testing.T) {
			before := len(logs.Find("request refused"))
			resp, err := c.call(tasksHandler(stubTasks{err: c.err}))
			require.NoError(t, err)
			assert.IsType(t, c.want, resp)
			e := errorBody(t, resp)
			assert.Equal(t, c.code, e.Code)
			assert.Equal(t, i18n.Render(i18n.English, c.msg, nil), e.Message)
			refused := logs.Find("request refused")
			require.Len(t, refused, before+1, "one Warn per refusal")
			assert.Equal(t, c.code, refused[len(refused)-1].Str("rule"))
		})
	}

	// A member who changes tasks too fast is told how long to wait.
	limited := stubTasks{err: &service.TooManyError{Limit: service.LimitTaskWrites, RetryAfter: 1500 * time.Millisecond}}
	for name, c := range map[string]struct {
		call func(h *handler.Handler) (any, error)
		want any
	}{
		"pause":  {pause, gen.PauseTask429JSONResponse{}},
		"resume": {resume, gen.ResumeTask429JSONResponse{}},
		"delete": {del, gen.DeleteTask429JSONResponse{}},
	} {
		resp, err := c.call(tasksHandler(limited))
		require.NoError(t, err, name)
		assert.IsType(t, c.want, resp, name)
		raw, err := json.Marshal(resp)
		require.NoError(t, err)
		assert.Contains(t, string(raw), `"too_many_requests"`, name)
	}

	// What is not a refusal goes up to the pipeline's internal-error answer.
	boom := errors.New("boom")
	for _, call := range []func(h *handler.Handler) (any, error){list, pause, resume, del} {
		_, err := call(tasksHandler(stubTasks{err: boom}))
		assert.ErrorIs(t, err, boom)
	}
	assert.NotContains(t, logs.Text(), "Plants")
}
