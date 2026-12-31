package handler_test

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	openapi_types "github.com/oapi-codegen/runtime/types"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/events"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// stubTasks answers every call with what it holds, and keeps the input it
// was given.
type stubTasks struct {
	now  service.Now
	up   service.Upcoming
	list service.TaskList
	task store.Task
	open uuid.UUID         // the task's open occurrence, as Get, Create and Update say
	from schedule.Date     // the day Create and Update say the task shows on Now from
	next service.Following // what Complete and Discard answer
	err  error
	got  *service.TaskInput
	// ticked is what SetStepTicked was last asked.
	ticked *tickCall
}

type tickCall struct {
	occurrence, step uuid.UUID
	ticked           bool
}

func (s stubTasks) SetStepTicked(_ context.Context, occurrenceID, stepID uuid.UUID, ticked bool) error {
	if s.ticked != nil {
		*s.ticked = tickCall{occurrenceID, stepID, ticked}
	}
	return s.err
}

func (s stubTasks) GetNow(context.Context) (service.Now, error)           { return s.now, s.err }
func (s stubTasks) GetUpcoming(context.Context) (service.Upcoming, error) { return s.up, s.err }
func (s stubTasks) Get(context.Context, uuid.UUID) (service.TaskDetail, error) {
	return service.TaskDetail{Task: s.task, Open: s.open}, s.err
}
func (s stubTasks) Complete(context.Context, uuid.UUID) (service.Following, error) {
	return s.next, s.err
}
func (s stubTasks) Discard(context.Context, uuid.UUID) (service.Following, error) {
	return s.next, s.err
}
func (s stubTasks) Undo(context.Context, uuid.UUID) error               { return s.err }
func (s stubTasks) ListTasks(context.Context) (service.TaskList, error) { return s.list, s.err }
func (s stubTasks) Pause(context.Context, uuid.UUID) (service.SavedTask, error) {
	return service.SavedTask{Task: s.task}, s.err
}
func (s stubTasks) Resume(context.Context, uuid.UUID) (service.SavedTask, error) {
	return service.SavedTask{Task: s.task, ShowsOnNowFrom: s.from}, s.err
}
func (s stubTasks) Delete(context.Context, uuid.UUID) error { return s.err }
func (s stubTasks) Create(_ context.Context, in service.TaskInput) (service.SavedTask, error) {
	if s.got != nil {
		*s.got = in
	}
	return service.SavedTask{Task: s.task, Open: s.open, ShowsOnNowFrom: s.from}, s.err
}

func (s stubTasks) Update(_ context.Context, _ uuid.UUID, in service.TaskInput) (service.SavedTask, error) {
	if s.got != nil {
		*s.got = in
	}
	return service.SavedTask{Task: s.task, Open: s.open, ShowsOnNowFrom: s.from}, s.err
}

type stubMembers struct {
	members []service.ListedMember
	err     error
}

func (s stubMembers) List(context.Context) ([]service.ListedMember, error) { return s.members, s.err }

func tasksHandler(s stubTasks) *handler.Handler { return handler.New(nil, nil, nil, nil).WithTasks(s) }

func when(t *testing.T, w any) gen.Schedule {
	t.Helper()
	s := gen.OneOffSchedule{Kind: gen.OneOff}
	switch v := w.(type) {
	case gen.OneOffOnDay:
		require.NoError(t, s.When.FromOneOffOnDay(v))
	case gen.OneOffByDeadline:
		require.NoError(t, s.When.FromOneOffByDeadline(v))
	case gen.OneOffNoDate:
		require.NoError(t, s.When.FromOneOffNoDate(v))
	}
	var out gen.Schedule
	require.NoError(t, out.FromOneOffSchedule(s))
	return out
}

func apiDate(d int) gen.OneOffOnDay {
	return gen.OneOffOnDay{Mode: gen.ScheduledDay, Date: openapi_types.Date{Time: time.Date(2026, 12, d, 0, 0, 0, 0, time.UTC)}}
}

func TestTaskAnswers(t *testing.T) {
	ctx, logs := logtest.Context(t, t.Context())
	member, room, shelf := uuid.New(), uuid.New(), uuid.New()
	placeIDs := []uuid.UUID{shelf, room}
	task := store.Task{
		ID: uuid.New(), Title: "Bins", Notes: "Blue",
		Schedule:   schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.Deadline, Date: schedule.Date{Year: 2026, Month: 12, Day: 9}}},
		AssigneeID: &member,
		Places:     []store.TaskPlace{{ID: shelf, Name: "Shelf", RoomID: room}, {ID: room, Name: "Garage", RoomID: room}},
		Steps:      []store.TaskStep{{ID: shelf, Text: "Lid", Ticked: true}, {ID: room, Text: "Kerb"}},
	}
	open := uuid.New()
	wantTask := `{"id":"` + task.ID.String() + `","title":"Bins","notes":"Blue",
		"schedule":{"kind":"oneOff","when":{"mode":"deadline","date":"2026-12-09"}},
		"miss_policy":"staysUntilHandled","paused":false,"items":[],
		"assignee_id":"` + member.String() + `","places":[{"id":"` + shelf.String() + `","name":"Shelf","room_id":"` + room.String() + `"},
		{"id":"` + room.String() + `","name":"Garage","room_id":"` + room.String() + `"}],
		"open_occurrence_id":"` + open.String() + `",
		"steps":[{"id":"` + shelf.String() + `","text":"Lid","ticked":true},{"id":"` + room.String() + `","text":"Kerb","ticked":false}]}`

	t.Run("get", func(t *testing.T) {
		resp, err := tasksHandler(stubTasks{task: task, open: open}).GetTask(ctx, gen.GetTaskRequestObject{TaskId: task.ID})
		require.NoError(t, err)
		raw, err := json.Marshal(resp)
		require.NoError(t, err)
		assert.JSONEq(t, strings.TrimSuffix(wantTask, "}")+`,"done_before":[]}`, string(raw))
	})
	t.Run("a task with nothing optional", func(t *testing.T) {
		bare := store.Task{ID: task.ID, Title: "x", Schedule: schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}}
		resp, err := tasksHandler(stubTasks{task: bare}).GetTask(ctx, gen.GetTaskRequestObject{TaskId: task.ID})
		require.NoError(t, err)
		raw, err := json.Marshal(resp)
		require.NoError(t, err)
		assert.JSONEq(t, `{"id":"`+task.ID.String()+`","title":"x","schedule":{"kind":"oneOff","when":{"mode":"noDate"}},"miss_policy":"staysUntilHandled","paused":false,"items":[],"places":[],"steps":[],"done_before":[]}`, string(raw))
	})
	t.Run("create maps the body", func(t *testing.T) {
		var got service.TaskInput
		notes := "n"
		body := &gen.TaskInput{Title: "Bins", Notes: &notes, Schedule: when(t, apiDate(7)), AssigneeId: &member, PlaceIds: &placeIDs}
		resp, err := tasksHandler(stubTasks{task: task, got: &got}).CreateTask(ctx, gen.CreateTaskRequestObject{Body: body})
		require.NoError(t, err)
		assert.IsType(t, gen.CreateTask201JSONResponse{}, resp)
		assert.Equal(t, service.TaskInput{
			Title: "Bins", Notes: "n", AssigneeID: &member, PlaceIDs: &placeIDs,
			Schedule: schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: schedule.Date{Year: 2026, Month: 12, Day: 7}}},
		}, got)
	})
	t.Run("update maps the body", func(t *testing.T) {
		var got service.TaskInput
		body := &gen.TaskInput{Title: "Bins", PlaceIds: &[]uuid.UUID{}, Schedule: when(t, gen.OneOffNoDate{Mode: gen.NoDate})}
		resp, err := tasksHandler(stubTasks{task: task, got: &got}).UpdateTask(ctx, gen.UpdateTaskRequestObject{TaskId: task.ID, Body: body})
		require.NoError(t, err)
		assert.IsType(t, gen.UpdateTask200JSONResponse{}, resp)
		assert.Equal(t, service.TaskInput{Title: "Bins", PlaceIDs: &[]uuid.UUID{}, Schedule: schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}}, got)
	})
	t.Run("a saved task says from which day it shows on Now", func(t *testing.T) {
		later := schedule.Date{Year: 2026, Month: 12, Day: 14}
		body := &gen.TaskInput{Title: "Bins", Schedule: when(t, gen.OneOffNoDate{Mode: gen.NoDate})}
		withDay := strings.TrimSuffix(wantTask, "}") + `,"shows_on_now_from":"2026-12-14"}`
		for name, call := range map[string]func(stubTasks) (any, error){
			"create": func(s stubTasks) (any, error) {
				return tasksHandler(s).CreateTask(ctx, gen.CreateTaskRequestObject{Body: body})
			},
			"update": func(s stubTasks) (any, error) {
				return tasksHandler(s).UpdateTask(ctx, gen.UpdateTaskRequestObject{TaskId: task.ID, Body: body})
			},
		} {
			resp, err := call(stubTasks{task: task, open: open, from: later})
			require.NoError(t, err)
			raw, err := json.Marshal(resp)
			require.NoError(t, err)
			assert.JSONEq(t, withDay, string(raw), name)
			resp, err = call(stubTasks{task: task, open: open})
			require.NoError(t, err)
			raw, err = json.Marshal(resp)
			require.NoError(t, err)
			assert.JSONEq(t, wantTask, string(raw), "%s: on Now today, nothing said", name)
		}
	})
	t.Run("a repeating task", func(t *testing.T) {
		monthly := schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
			Interval: schedule.Interval{Every: 2, Unit: schedule.Weeks}, FirstDue: schedule.Date{Year: 2026, Month: 12, Day: 9},
			End: schedule.Date{Year: 2027, Month: 3, Day: 1},
		}}
		rep := store.Task{ID: task.ID, Title: "Filter", Schedule: monthly}
		resp, err := tasksHandler(stubTasks{task: rep}).GetTask(ctx, gen.GetTaskRequestObject{TaskId: task.ID})
		require.NoError(t, err)
		raw, err := json.Marshal(resp)
		require.NoError(t, err)
		assert.JSONEq(t, `{"id":"`+task.ID.String()+`","title":"Filter",
			"schedule":{"kind":"afterCompletion","every":2,"unit":"weeks","firstDue":"2026-12-09","end":"2027-03-01"},
			"miss_policy":"staysUntilHandled","paused":false,"items":[],"places":[],"steps":[],"done_before":[]}`, string(raw))

		var body gen.TaskInput
		require.NoError(t, json.Unmarshal([]byte(`{"title":"Filter","schedule":{"kind":"afterCompletion","every":2,"unit":"weeks","firstDue":"2026-12-09","end":"2027-03-01"}}`), &body))
		var got service.TaskInput
		_, err = tasksHandler(stubTasks{task: rep, got: &got}).CreateTask(ctx, gen.CreateTaskRequestObject{Body: &body})
		require.NoError(t, err)
		assert.Equal(t, service.TaskInput{Title: "Filter", Schedule: monthly}, got, "the body maps onto the engine's schedule")

		now := service.Now{DueToday: []store.NowOccurrence{{ID: uuid.New(), Due: monthly.AfterCompletion.FirstDue, Task: rep}}}
		nowResp, err := tasksHandler(stubTasks{now: now}).GetNow(ctx, gen.GetNowRequestObject{})
		require.NoError(t, err)
		raw, err = json.Marshal(nowResp)
		require.NoError(t, err)
		assert.Contains(t, string(raw), `"schedule":{"end":"2027-03-01","every":2,"firstDue":"2026-12-09","kind":"afterCompletion","unit":"weeks"}`)
		assert.Empty(t, logs.Find("entry left out of Now: its schedule cannot be sent"))
	})
	t.Run("a calendar schedule and a miss policy", func(t *testing.T) {
		wed := time.Wednesday
		from := schedule.Date{Year: 2026, Month: 12, Day: 2}
		cases := map[string]struct {
			rule string
			cal  schedule.Calendar
		}{
			"interval": {`{"pattern":"interval","every":2,"unit":"weeks"}`,
				schedule.Calendar{Pattern: schedule.EveryInterval, Every: 2, Unit: schedule.Weeks}},
			"weekdays": {`{"pattern":"weekdays","every":1,"weekdays":["thursday","monday"]}`,
				schedule.Calendar{Pattern: schedule.ChosenWeekdays, Every: 1, Weekdays: []time.Weekday{time.Thursday, time.Monday}}},
			"day of month": {`{"pattern":"dayOfMonth","every":2,"day":31}`,
				schedule.Calendar{Pattern: schedule.DayOfMonth, Every: 2, DayOfMonth: 31}},
			"nth weekday": {`{"pattern":"nthWeekday","every":3,"ordinal":"first","weekday":"wednesday"}`,
				schedule.Calendar{Pattern: schedule.NthWeekday, Every: 3, Ordinal: 1, Weekday: &wed}},
			"last weekday": {`{"pattern":"nthWeekday","every":1,"ordinal":"last","weekday":"wednesday"}`,
				schedule.Calendar{Pattern: schedule.NthWeekday, Every: 1, Ordinal: schedule.Last, Weekday: &wed}},
		}
		for name, c := range cases {
			t.Run(name, func(t *testing.T) {
				sch := `{"kind":"calendar","from":"2026-12-02","end":"2027-12-31","rule":` + c.rule + `}`
				c.cal.From, c.cal.End = from, schedule.Date{Year: 2027, Month: 12, Day: 31}
				want := schedule.Schedule{Kind: schedule.CalendarKind, Calendar: c.cal}

				var body gen.TaskInput
				require.NoError(t, json.Unmarshal([]byte(`{"title":"Bins","schedule":`+sch+`,"miss_policy":"autoDiscard"}`), &body))
				var got service.TaskInput
				_, err := tasksHandler(stubTasks{task: task, got: &got}).CreateTask(ctx, gen.CreateTaskRequestObject{Body: &body})
				require.NoError(t, err)
				assert.Equal(t, service.TaskInput{Title: "Bins", Schedule: want, Policy: schedule.AutoDiscard}, got,
					"the body maps onto the engine's schedule and policy; whether a task may have them is the service's rule")

				// A stored calendar task reads back in the contract's form,
				// with its policy, on getTask and on Now.
				cal := store.Task{ID: task.ID, Title: "Bins", Schedule: want, Policy: schedule.AutoDiscard}
				resp, err := tasksHandler(stubTasks{task: cal}).GetTask(ctx, gen.GetTaskRequestObject{TaskId: task.ID})
				require.NoError(t, err)
				raw, err := json.Marshal(resp)
				require.NoError(t, err)
				assert.JSONEq(t, `{"id":"`+task.ID.String()+`","title":"Bins","schedule":`+sch+`,"miss_policy":"autoDiscard","paused":false,"items":[],"places":[],"steps":[],"done_before":[]}`, string(raw))
				now := service.Now{DueToday: []store.NowOccurrence{{ID: uuid.New(), Due: from, Task: cal}}}
				nowResp, err := tasksHandler(stubTasks{now: now}).GetNow(ctx, gen.GetNowRequestObject{})
				require.NoError(t, err)
				nr := nowResp.(gen.GetNow200JSONResponse)
				require.Len(t, nr.DueToday, 1)
				raw, err = json.Marshal(nr.DueToday[0].Schedule)
				require.NoError(t, err)
				assert.JSONEq(t, sch, string(raw))
			})
		}

		for value, policy := range map[string]schedule.MissPolicy{"autoDiscard": schedule.AutoDiscard, "staysUntilHandled": schedule.StaysUntilHandled} {
			var body gen.TaskInput
			require.NoError(t, json.Unmarshal([]byte(`{"title":"x","schedule":{"kind":"oneOff","when":{"mode":"noDate"}},"miss_policy":"`+value+`"}`), &body))
			var got service.TaskInput
			_, err := tasksHandler(stubTasks{task: task, got: &got}).UpdateTask(ctx, gen.UpdateTaskRequestObject{TaskId: task.ID, Body: &body})
			require.NoError(t, err)
			assert.Equal(t, policy, got.Policy, value)
		}
		var body gen.TaskInput
		require.NoError(t, json.Unmarshal([]byte(`{"title":"x","schedule":{"kind":"oneOff","when":{"mode":"noDate"}},"miss_policy":"sometimes"}`), &body))
		var got service.TaskInput
		_, err := tasksHandler(stubTasks{task: task, got: &got}).CreateTask(ctx, gen.CreateTaskRequestObject{Body: &body})
		require.NoError(t, err)
		assert.NotContains(t, []schedule.MissPolicy{0, schedule.AutoDiscard, schedule.StaysUntilHandled}, got.Policy,
			"a policy the engine does not know is never taken as the default")
	})
	t.Run("actions", func(t *testing.T) {
		h := tasksHandler(stubTasks{})
		c, err := h.CompleteOccurrence(ctx, gen.CompleteOccurrenceRequestObject{OccurrenceId: uuid.New()})
		require.NoError(t, err)
		raw, err := json.Marshal(c)
		require.NoError(t, err)
		assert.JSONEq(t, `{}`, string(raw), "nothing follows: no next_date or id, and nothing about the occurrence closed")
		d, err := h.DiscardOccurrence(ctx, gen.DiscardOccurrenceRequestObject{OccurrenceId: uuid.New()})
		require.NoError(t, err)
		assert.Equal(t, gen.DiscardOccurrence200JSONResponse{}, d)

		nextID := uuid.New()
		h = tasksHandler(stubTasks{next: service.Following{ID: nextID, Date: schedule.Date{Year: 2027, Month: 1, Day: 6}}})
		following := `{"next_date":"2027-01-06","next_occurrence_id":"` + nextID.String() + `"}`
		c, err = h.CompleteOccurrence(ctx, gen.CompleteOccurrenceRequestObject{OccurrenceId: uuid.New()})
		require.NoError(t, err)
		raw, err = json.Marshal(c)
		require.NoError(t, err)
		assert.JSONEq(t, following, string(raw))
		d, err = h.DiscardOccurrence(ctx, gen.DiscardOccurrenceRequestObject{OccurrenceId: uuid.New()})
		require.NoError(t, err)
		raw, err = json.Marshal(d)
		require.NoError(t, err)
		assert.JSONEq(t, following, string(raw))
		u, err := h.UndoOccurrence(ctx, gen.UndoOccurrenceRequestObject{OccurrenceId: uuid.New()})
		require.NoError(t, err)
		assert.Equal(t, gen.UndoOccurrence204Response{}, u)
	})

	// Every refusal: its type, code and translated message.
	body := &gen.TaskInput{Title: "x", Schedule: when(t, gen.OneOffNoDate{Mode: gen.NoDate})}
	create := func(h *handler.Handler) (any, error) {
		return h.CreateTask(ctx, gen.CreateTaskRequestObject{Body: body})
	}
	update := func(h *handler.Handler) (any, error) {
		return h.UpdateTask(ctx, gen.UpdateTaskRequestObject{TaskId: task.ID, Body: body})
	}
	occ := uuid.New()
	complete := func(h *handler.Handler) (any, error) {
		return h.CompleteOccurrence(ctx, gen.CompleteOccurrenceRequestObject{OccurrenceId: occ})
	}
	discard := func(h *handler.Handler) (any, error) {
		return h.DiscardOccurrence(ctx, gen.DiscardOccurrenceRequestObject{OccurrenceId: occ})
	}
	undo := func(h *handler.Handler) (any, error) {
		return h.UndoOccurrence(ctx, gen.UndoOccurrenceRequestObject{OccurrenceId: occ})
	}
	getNow := func(h *handler.Handler) (any, error) {
		return h.GetNow(ctx, gen.GetNowRequestObject{})
	}
	getUpcoming := func(h *handler.Handler) (any, error) {
		return h.GetUpcoming(ctx, gen.GetUpcomingRequestObject{})
	}
	get := func(h *handler.Handler) (any, error) {
		return h.GetTask(ctx, gen.GetTaskRequestObject{TaskId: task.ID})
	}
	type refusalCase struct {
		err   error
		call  func(h *handler.Handler) (any, error)
		want  any
		code  string
		msg   i18n.MessageID
		field string
	}
	tickStep := func(h *handler.Handler) (any, error) {
		return h.SetStepTicked(ctx, gen.SetStepTickedRequestObject{OccurrenceId: occ, StepId: uuid.New(), Body: &gen.StepTick{Ticked: true}})
	}
	cases := map[string]refusalCase{
		"tick not found":          {service.ErrOccurrenceNotFound, tickStep, gen.SetStepTicked404JSONResponse{}, "occurrence_not_found", i18n.ErrorOccurrenceNotFound, ""},
		"tick not open":           {service.ErrOccurrenceNotOpen, tickStep, gen.SetStepTicked409JSONResponse{}, "occurrence_not_open", i18n.ErrorOccurrenceNotOpen, ""},
		"get not found":           {service.ErrTaskNotFound, get, gen.GetTask404JSONResponse{}, "task_not_found", i18n.ErrorTaskNotFound, ""},
		"update not found":        {service.ErrTaskNotFound, update, gen.UpdateTask404JSONResponse{}, "task_not_found", i18n.ErrorTaskNotFound, ""},
		"complete not found":      {service.ErrOccurrenceNotFound, complete, gen.CompleteOccurrence404JSONResponse{}, "occurrence_not_found", i18n.ErrorOccurrenceNotFound, ""},
		"discard not found":       {service.ErrOccurrenceNotFound, discard, gen.DiscardOccurrence404JSONResponse{}, "occurrence_not_found", i18n.ErrorOccurrenceNotFound, ""},
		"undo not found":          {service.ErrOccurrenceNotFound, undo, gen.UndoOccurrence404JSONResponse{}, "occurrence_not_found", i18n.ErrorOccurrenceNotFound, ""},
		"complete not open":       {service.ErrOccurrenceNotOpen, complete, gen.CompleteOccurrence409JSONResponse{}, "occurrence_not_open", i18n.ErrorOccurrenceNotOpen, ""},
		"discard not open":        {service.ErrOccurrenceNotOpen, discard, gen.DiscardOccurrence409JSONResponse{}, "occurrence_not_open", i18n.ErrorOccurrenceNotOpen, ""},
		"undo too late":           {service.ErrCannotUndo, undo, gen.UndoOccurrence409JSONResponse{}, "cannot_undo", i18n.ErrorCannotUndo, ""},
		"create too many":         {service.ErrTooManyTasks, create, gen.CreateTask409JSONResponse{}, "too_many_tasks", i18n.ErrorTooManyTasks, ""},
		"update too many":         {service.ErrTooManyTasks, update, gen.UpdateTask409JSONResponse{}, "too_many_tasks", i18n.ErrorTooManyTasks, ""},
		"create busy":             {service.ErrTasksBusy, create, gen.CreateTask503JSONResponse{}, "unavailable", i18n.ErrorTasksBusy, ""},
		"update busy":             {service.ErrTasksBusy, update, gen.UpdateTask503JSONResponse{}, "unavailable", i18n.ErrorTasksBusy, ""},
		"undo busy":               {service.ErrTasksBusy, undo, gen.UndoOccurrence503JSONResponse{}, "unavailable", i18n.ErrorTasksBusy, ""},
		"now busy":                {service.ErrTasksBusy, getNow, gen.GetNow503JSONResponse{}, "unavailable", i18n.ErrorNowBusy, ""},
		"upcoming busy":           {service.ErrTasksBusy, getUpcoming, gen.GetUpcoming503JSONResponse{}, "unavailable", i18n.ErrorNowBusy, ""},
		"create schedule in past": {&schedule.ValidationError{Field: "oneOff.date", Reason: schedule.OneOffDatePast}, create, gen.CreateTask422JSONResponse{}, "invalid_schedule", i18n.ScheduleInvalidOneOffDatePast, "oneOff.date"},
		"update schedule in past": {&schedule.ValidationError{Field: "oneOff.date", Reason: schedule.OneOffDatePast}, update, gen.UpdateTask422JSONResponse{}, "invalid_schedule", i18n.ScheduleInvalidOneOffDatePast, "oneOff.date"},
		"create calendar kind":    {&schedule.ValidationError{Field: "kind", Reason: schedule.KindUnknown}, create, gen.CreateTask422JSONResponse{}, "invalid_schedule", i18n.ScheduleInvalidKindUnknown, "kind"},
		"update another policy":   {&schedule.ValidationError{Field: "policy", Reason: schedule.PolicyUnknown}, update, gen.UpdateTask422JSONResponse{}, "invalid_schedule", i18n.ScheduleInvalidPolicyUnknown, "policy"},
	}
	for name, c := range map[string]struct {
		err   error
		code  string
		msg   i18n.MessageID
		field string
	}{
		"title blank":      {service.ErrTitleBlank, "invalid_title", i18n.ErrorInvalidTitleBlank, "/title"},
		"title too long":   {service.ErrTitleTooLong, "invalid_title", i18n.ErrorInvalidTitleTooLong, "/title"},
		"title characters": {service.ErrTitleUnusable, "invalid_title", i18n.ErrorInvalidTitleCharacters, "/title"},
		"notes too long":   {service.ErrNotesTooLong, "invalid_notes", i18n.ErrorInvalidNotesTooLong, "/notes"},
		"notes characters": {service.ErrNotesUnusable, "invalid_notes", i18n.ErrorInvalidNotesCharacters, "/notes"},
		"member not found": {service.ErrAssigneeNotFound, "member_not_found", i18n.ErrorTaskMemberNotFound, "/assignee_id"},
		"item not found":   {service.ErrTaskItemNotFound, "item_not_found", i18n.ErrorTaskItemNotFound, "/item_ids"},
		"too many items":   {service.ErrTooManyTaskItems, "too_many_task_items", i18n.ErrorTooManyTaskItems, "/item_ids"},
		"place not found":  {service.ErrTaskPlaceNotFound, "place_not_found", i18n.ErrorTaskPlaceNotFound, "/place_ids"},
		"too many places":  {service.ErrTooManyTaskPlaces, "too_many_task_places", i18n.ErrorTooManyTaskPlaces, "/place_ids"},
		"too many steps":   {service.ErrTooManyTaskSteps, "too_many_task_steps", i18n.ErrorTooManyTaskSteps, "/steps"},
		"step blank":       {&service.StepTextError{Index: 0, Reason: service.ErrStepBlank}, "invalid_task_step", i18n.ErrorInvalidTaskStepBlank, "/steps/0/text"},
		"step too long":    {&service.StepTextError{Index: 2, Reason: service.ErrStepTooLong}, "invalid_task_step", i18n.ErrorInvalidTaskStepTooLong, "/steps/2/text"},
		"step characters":  {&service.StepTextError{Index: 19, Reason: service.ErrStepUnusable}, "invalid_task_step", i18n.ErrorInvalidTaskStepCharacters, "/steps/19/text"},
	} {
		cases["create "+name] = refusalCase{c.err, create, gen.CreateTask422JSONResponse{}, c.code, c.msg, c.field}
		cases["update "+name] = refusalCase{c.err, update, gen.UpdateTask422JSONResponse{}, c.code, c.msg, c.field}
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			before := len(logs.Find("request refused"))
			resp, err := tc.call(tasksHandler(stubTasks{err: tc.err}))
			require.NoError(t, err)
			assert.IsType(t, tc.want, resp)
			e := errorBody(t, resp)
			assert.Equal(t, tc.code, e.Code)
			if tc.code == "invalid_schedule" {
				assert.NotEmpty(t, e.Message)
			} else {
				assert.Equal(t, i18n.Render(i18n.English, tc.msg, nil), e.Message)
			}
			refused := logs.Find("request refused")
			require.Len(t, refused, before+1, "one Warn per refusal")
			last := refused[len(refused)-1]
			assert.Equal(t, "WARN", last.Level)
			assert.Equal(t, tc.code, last.Str("rule"))
			assert.Equal(t, tc.field, last.Str("field"))
		})
	}

	// A member who changes tasks too fast is told how long to wait.
	wait := &service.TooManyError{Limit: service.LimitTaskWrites, RetryAfter: 1500 * time.Millisecond}
	limited := stubTasks{err: wait}
	for name, c := range map[string]struct {
		call func(h *handler.Handler) (any, error)
		want any
	}{
		"create":   {create, gen.CreateTask429JSONResponse{}},
		"update":   {update, gen.UpdateTask429JSONResponse{}},
		"complete": {complete, gen.CompleteOccurrence429JSONResponse{}},
		"discard":  {discard, gen.DiscardOccurrence429JSONResponse{}},
		"undo":     {undo, gen.UndoOccurrence429JSONResponse{}},
		"tick":     {tickStep, gen.SetStepTicked429JSONResponse{}},
	} {
		resp, err := c.call(tasksHandler(limited))
		require.NoError(t, err, name)
		assert.IsType(t, c.want, resp, name)
		raw, err := json.Marshal(resp)
		require.NoError(t, err)
		assert.Contains(t, string(raw), `"too_many_requests"`, name)
	}
	created, err := create(tasksHandler(limited))
	require.NoError(t, err)
	assert.Equal(t, 2, *created.(gen.CreateTask429JSONResponse).Headers.RetryAfter)

	// What is not a refusal goes up to the pipeline's internal-error answer.
	boom := errors.New("boom")
	for _, call := range []func(h *handler.Handler) (any, error){create, update, complete, discard, undo, get, tickStep} {
		_, err := call(tasksHandler(stubTasks{err: boom}))
		assert.ErrorIs(t, err, boom)
	}
	_, err = tasksHandler(stubTasks{err: boom}).GetNow(ctx, gen.GetNowRequestObject{})
	assert.ErrorIs(t, err, boom)

	// No title or notes reach the log.
	assert.NotContains(t, logs.Text(), "Bins")
}

func TestNowAnswer(t *testing.T) {
	ctx := t.Context()
	member := store.Member{ID: uuid.New(), Name: "Sam", Colour: "lime"}
	room := uuid.New()
	places := []store.TaskPlace{{ID: room, Name: "Kitchen", RoomID: room}}
	entry := store.NowOccurrence{
		ID: uuid.New(), Due: schedule.Date{Year: 2026, Month: 12, Day: 6},
		Task: store.Task{ID: uuid.New(), Title: "Bins", Notes: "never shown on Now",
			Schedule: schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: schedule.Date{Year: 2026, Month: 12, Day: 6}}},
			Places:   places, Steps: []store.TaskStep{{ID: room, Text: "Lid", Ticked: true}}},
		Assignee: &member,
	}
	undated := store.NowOccurrence{ID: uuid.New(), Task: store.Task{ID: uuid.New(), Title: "Whenever",
		Schedule: schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}}}
	resp, err := tasksHandler(stubTasks{now: service.Now{
		Today: schedule.Date{Year: 2026, Month: 12, Day: 7}, DueToday: []store.NowOccurrence{}, StillOpen: []store.NowOccurrence{entry},
		AnyTime: []store.NowOccurrence{undated},
	}}).GetNow(ctx, gen.GetNowRequestObject{})
	require.NoError(t, err)
	raw, err := json.Marshal(resp)
	require.NoError(t, err)
	assert.JSONEq(t, `{
		"today": "2026-12-07",
		"due_today": [],
		"still_open": [{
			"occurrence_id": "`+entry.ID.String()+`", "task_id": "`+entry.Task.ID.String()+`", "title": "Bins",
			"schedule": {"kind": "oneOff", "when": {"mode": "scheduledDay", "date": "2026-12-06"}},
			"date": "2026-12-06",
			"assignee": {"id": "`+member.ID.String()+`", "name": "Sam", "colour": "lime"},
			"places": [{"id": "`+room.String()+`", "name": "Kitchen", "room_id": "`+room.String()+`"}],
			"steps": [{"id": "`+room.String()+`", "text": "Lid", "ticked": true}]
		}],
		"any_time": [{
			"occurrence_id": "`+undated.ID.String()+`", "task_id": "`+undated.Task.ID.String()+`", "title": "Whenever",
			"schedule": {"kind": "oneOff", "when": {"mode": "noDate"}}, "places": [], "steps": []
		}]
	}`, string(raw))

	// Empty sections are empty arrays, not null.
	resp, err = tasksHandler(stubTasks{now: service.Now{Today: schedule.Date{Year: 2026, Month: 12, Day: 7}}}).GetNow(ctx, gen.GetNowRequestObject{})
	require.NoError(t, err)
	raw, err = json.Marshal(resp)
	require.NoError(t, err)
	assert.JSONEq(t, `{"today":"2026-12-07","due_today":[],"still_open":[],"any_time":[]}`, string(raw))
}

// An entry whose schedule the contract cannot carry is left out of Now, and
// the bug is logged with its ids, never silently.
func TestNowLogsAnEntryItLeavesOut(t *testing.T) {
	ctx, logs := logtest.Context(t, t.Context())
	kept := store.NowOccurrence{ID: uuid.New(), Task: store.Task{ID: uuid.New(), Title: "Kept",
		Schedule: schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}}}
	unknown := store.NowOccurrence{ID: uuid.New(), Task: store.Task{ID: uuid.New(), Title: "secret title",
		Schedule: schedule.Schedule{Kind: schedule.Kind(99)}}}
	resp, err := tasksHandler(stubTasks{now: service.Now{
		Today: schedule.Date{Year: 2026, Month: 12, Day: 7}, AnyTime: []store.NowOccurrence{unknown, kept},
	}}).GetNow(ctx, gen.GetNowRequestObject{})
	require.NoError(t, err)
	now, ok := resp.(gen.GetNow200JSONResponse)
	require.True(t, ok)
	require.Len(t, now.AnyTime, 1)
	assert.Equal(t, kept.ID, now.AnyTime[0].OccurrenceId)
	line := logs.One("entry left out of Now: its schedule cannot be sent")
	assert.Equal(t, "ERROR", line.Level)
	assert.Equal(t, unknown.Task.ID.String(), line.Str(observability.KeyTaskID))
	assert.Equal(t, unknown.ID.String(), line.Str(observability.KeyOccurrenceID))
	assert.NotContains(t, logs.Text(), "secret title")
}

func TestMembersAnswer(t *testing.T) {
	a := store.Member{ID: uuid.New(), Name: "Sam", Colour: "magenta", Language: "fr", Owner: true}
	b := store.Member{ID: uuid.New(), Name: "Kim", Colour: "sky"}
	h := handler.New(nil, nil, nil, nil).WithMembers(stubMembers{members: []service.ListedMember{{Member: a}, {Member: b, TwoStep: true}}})
	resp, err := h.ListMembers(t.Context(), gen.ListMembersRequestObject{})
	require.NoError(t, err)
	raw, err := json.Marshal(resp)
	require.NoError(t, err)
	assert.JSONEq(t, `[{"id":"`+a.ID.String()+`","name":"Sam","colour":"magenta","owner":true},{"id":"`+b.ID.String()+`","name":"Kim","colour":"sky","owner":false,"two_step_sign_in":true}]`, string(raw),
		"no email or language; the owner marked, and who has two-step sign-in on")

	resp, err = handler.New(nil, nil, nil, nil).WithMembers(stubMembers{}).ListMembers(t.Context(), gen.ListMembersRequestObject{})
	require.NoError(t, err)
	raw, err = json.Marshal(resp)
	require.NoError(t, err)
	assert.JSONEq(t, `[]`, string(raw))
}

func TestTasksChangedIsEncoded(t *testing.T) {
	raw, err := handler.EncodeLive(events.Message{Type: events.TypeTasksChanged})
	require.NoError(t, err)
	assert.JSONEq(t, `{"type":"tasks.changed"}`, string(raw))
}

func TestUpcomingAnswer(t *testing.T) {
	ctx := t.Context()
	member := store.Member{ID: uuid.New(), Name: "Sam", Colour: "lime"}
	room := uuid.New()
	d := func(day int) schedule.Date { return schedule.Date{Year: 2026, Month: 12, Day: day} }
	eightThirty, err := schedule.NewTimeOfDay(8, 30)
	require.NoError(t, err)
	open := store.NowOccurrence{
		ID: uuid.New(), Due: d(9),
		Task: store.Task{ID: uuid.New(), Title: "Milk", Notes: "never sent",
			Schedule:  schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.Deadline, Date: d(9)}},
			TimeOfDay: eightThirty, Places: []store.TaskPlace{{ID: room, Name: "Kitchen", RoomID: room}},
			Steps: []store.TaskStep{{ID: room, Text: "Shake"}}},
		Assignee: &member,
	}
	projection := store.NowOccurrence{Due: d(9), Task: store.Task{ID: uuid.New(), Title: "Bins",
		Schedule: schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}}}
	resp, err := tasksHandler(stubTasks{up: service.Upcoming{
		Today: d(7), From: d(8), To: schedule.Date{Year: 2027, Month: 1, Day: 11},
		Tasks: []store.NowOccurrence{open, projection},
		Days: []service.UpcomingDay{{Date: d(9), Entries: []service.UpcomingEntry{
			{Occurrence: open, Actionable: true, Deadline: true}, {Occurrence: projection},
		}}},
	}}).GetUpcoming(ctx, gen.GetUpcomingRequestObject{})
	require.NoError(t, err)
	raw, err := json.Marshal(resp)
	require.NoError(t, err)
	assert.JSONEq(t, `{
		"today": "2026-12-07", "from": "2026-12-08", "to": "2027-01-11",
		"tasks": [{
			"id": "`+open.Task.ID.String()+`", "title": "Milk", "time_of_day": "08:30",
			"schedule": {"kind": "oneOff", "when": {"mode": "deadline", "date": "2026-12-09"}},
			"assignee": {"id": "`+member.ID.String()+`", "name": "Sam", "colour": "lime"},
			"places": [{"id": "`+room.String()+`", "name": "Kitchen", "room_id": "`+room.String()+`"}],
			"steps": [{"id": "`+room.String()+`", "text": "Shake", "ticked": false}]
		}, {
			"id": "`+projection.Task.ID.String()+`", "title": "Bins",
			"schedule": {"kind": "oneOff", "when": {"mode": "noDate"}}, "places": [], "steps": []
		}],
		"days": [{"date": "2026-12-09", "entries": [
			{"task_id": "`+open.Task.ID.String()+`", "occurrence_id": "`+open.ID.String()+`", "actionable": true, "deadline": true},
			{"task_id": "`+projection.Task.ID.String()+`", "actionable": false, "deadline": false}
		]}]
	}`, string(raw))

	resp, err = tasksHandler(stubTasks{up: service.Upcoming{Today: d(7), From: d(8), To: d(9)}}).GetUpcoming(ctx, gen.GetUpcomingRequestObject{})
	require.NoError(t, err)
	raw, err = json.Marshal(resp)
	require.NoError(t, err)
	assert.JSONEq(t, `{"today":"2026-12-07","from":"2026-12-08","to":"2026-12-09","tasks":[],"days":[]}`, string(raw))
}

func dailyTask(i int) store.NowOccurrence {
	return store.NowOccurrence{
		ID: uuid.New(), Due: schedule.Date{Year: 2026, Month: 12, Day: 8},
		Task: store.Task{
			ID: uuid.New(), Title: strings.Repeat("t", 100), CreatedAt: time.Unix(int64(i), 0),
			Places: []store.TaskPlace{{ID: uuid.New(), Name: "Kitchen", RoomID: uuid.New()}},
			Schedule: schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
				Pattern: schedule.EveryInterval, Every: 1, Unit: schedule.Days, From: schedule.Date{Year: 2026, Month: 12, Day: 1},
			}},
		},
		Assignee: &store.Member{ID: uuid.New(), Name: "Sam", Colour: "lime"},
	}
}

// upcomingOf is what the service answers for tasks daily tasks over days days.
func upcomingOf(tasks, days int) service.Upcoming {
	up := service.Upcoming{
		Today: schedule.Date{Year: 2026, Month: 12, Day: 7}, From: schedule.Date{Year: 2026, Month: 12, Day: 8},
		To: schedule.Date{Year: 2027, Month: 1, Day: 11},
	}
	for i := range tasks {
		up.Tasks = append(up.Tasks, dailyTask(i))
	}
	for d := range days {
		day := service.UpcomingDay{Date: schedule.Date{Year: 2026, Month: 12, Day: 8}.AddDays(d)}
		for _, o := range up.Tasks {
			e := service.UpcomingEntry{Occurrence: o, Actionable: d == 0}
			e.Occurrence.Due = day.Date
			day.Entries = append(day.Entries, e)
		}
		up.Days = append(up.Days, day)
	}
	return up
}

// Each task is sent once, and each entry carries only its reference: the
// worst plausible household (a thousand daily tasks, every one with an
// assignee and a room, on every day of the window) answers in the low
// megabytes, and what it costs grows with the entries, not with the entries
// times a task's size.
func TestUpcomingSendsEachTaskOnce(t *testing.T) {
	up := upcomingOf(1000, 35)
	resp, err := tasksHandler(stubTasks{up: up}).GetUpcoming(t.Context(), gen.GetUpcomingRequestObject{})
	require.NoError(t, err)
	body, err := json.Marshal(resp)
	require.NoError(t, err)
	assert.Less(t, len(body), 4<<20, "35,000 entries in the low megabytes")
	answer, ok := resp.(gen.GetUpcoming200JSONResponse)
	require.True(t, ok)
	assert.Len(t, answer.Tasks, 1000)
	assert.Len(t, answer.Days, 35)
	assert.Len(t, answer.Days[0].Entries, 1000)
	assert.Equal(t, 36, strings.Count(string(body), up.Tasks[0].Task.ID.String()), "its object once, then one reference per date, nothing else")

	// Linear: the work per entry is a small constant, because nothing about
	// a task is converted per entry.
	cost := func(days int) float64 {
		u := upcomingOf(1000, days)
		h := tasksHandler(stubTasks{up: u})
		return testing.AllocsPerRun(3, func() {
			_, _ = h.GetUpcoming(t.Context(), gen.GetUpcomingRequestObject{})
		})
	}
	one, all := cost(1), cost(35)
	t.Logf("body %d bytes, allocations %v then %v", len(body), one, all)
	assert.Less(t, (all-one)/(34*1000), 3.0, "allocations per extra entry: %.2f", (all-one)/(34*1000))
}

// A task whose schedule the contract cannot carry is left out with all its
// entries, logged once however many dates it is on, and the day that held
// only it is not sent empty.
func TestUpcomingLogsATaskItLeavesOut(t *testing.T) {
	ctx, logs := logtest.Context(t, t.Context())
	up := upcomingOf(2, 3)
	up.Tasks[0].Task.Schedule = schedule.Schedule{Kind: schedule.Kind(99)}
	up.Tasks[0].Task.Title = "secret title"
	for i := range up.Days {
		up.Days[i].Entries[0].Occurrence = up.Tasks[0]
	}
	up.Days = append(up.Days, service.UpcomingDay{
		Date:    schedule.Date{Year: 2026, Month: 12, Day: 20},
		Entries: []service.UpcomingEntry{{Occurrence: up.Tasks[0]}},
	})

	resp, err := tasksHandler(stubTasks{up: up}).GetUpcoming(ctx, gen.GetUpcomingRequestObject{})
	require.NoError(t, err)
	answer, ok := resp.(gen.GetUpcoming200JSONResponse)
	require.True(t, ok)
	require.Len(t, answer.Tasks, 1)
	assert.Equal(t, up.Tasks[1].Task.ID, answer.Tasks[0].Id)
	require.Len(t, answer.Days, 3, "the day with only the bad task is not sent")
	for _, d := range answer.Days {
		require.Len(t, d.Entries, 1)
		assert.Equal(t, up.Tasks[1].Task.ID, d.Entries[0].TaskId)
	}
	line := logs.One("task left out of Upcoming: its schedule cannot be sent")
	assert.Equal(t, "ERROR", line.Level)
	assert.Equal(t, up.Tasks[0].Task.ID.String(), line.Str(observability.KeyTaskID))
	assert.NotContains(t, logs.Text(), "secret title")
}

func TestSettingAStepTicked(t *testing.T) {
	ctx, _ := logtest.Context(t, t.Context())
	occurrence, step := uuid.New(), uuid.New()
	for _, ticked := range []bool{true, false} {
		var got tickCall
		resp, err := tasksHandler(stubTasks{ticked: &got}).SetStepTicked(ctx, gen.SetStepTickedRequestObject{
			OccurrenceId: occurrence, StepId: step, Body: &gen.StepTick{Ticked: ticked},
		})
		require.NoError(t, err)
		assert.Equal(t, gen.SetStepTicked204Response{}, resp)
		assert.Equal(t, tickCall{occurrence, step, ticked}, got)
	}
	resp, err := tasksHandler(stubTasks{}).SetStepTicked(ctx, gen.SetStepTickedRequestObject{})
	require.NoError(t, err)
	assert.IsType(t, gen.SetStepTicked400JSONResponse{}, resp)
}

// Steps left out, emptied or a list are told apart, ids and order kept.
func TestATasksStepsAreMapped(t *testing.T) {
	ctx, _ := logtest.Context(t, t.Context())
	id := uuid.New()
	for body, want := range map[string]*[]service.StepInput{
		``:            nil,
		`,"steps":[]`: {},
		`,"steps":[{"text":"b"},{"id":"` + id.String() + `","text":"a"}]`: {{Text: "b"}, {ID: &id, Text: "a"}},
	} {
		var in gen.TaskInput
		require.NoError(t, json.Unmarshal([]byte(`{"title":"t","schedule":{"kind":"oneOff","when":{"mode":"noDate"}}`+body+`}`), &in))
		var got service.TaskInput
		task := store.Task{Schedule: schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}}
		_, err := tasksHandler(stubTasks{task: task, got: &got}).UpdateTask(ctx, gen.UpdateTaskRequestObject{Body: &in})
		require.NoError(t, err)
		assert.Equal(t, want, got.Steps, body)
	}
}
