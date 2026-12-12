package handler_test

import (
	"context"
	"encoding/json"
	"errors"
	"github.com/google/uuid"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// recordingPreviewer records the schedule it is given and answers with res
// and err.
type recordingPreviewer struct {
	got  schedule.Schedule
	task uuid.UUID // the task of an edit's preview; uuid.Nil for a new task's
	// policy is the miss policy an edit's preview was given; 0 for none.
	policy schedule.MissPolicy
	res    service.SchedulePreview
	err    error
}

func (p *recordingPreviewer) Preview(_ context.Context, s schedule.Schedule, _ *string) (service.SchedulePreview, error) {
	p.got = s
	return p.res, p.err
}

func (p *recordingPreviewer) PreviewEdit(_ context.Context, task uuid.UUID, s schedule.Schedule, policy schedule.MissPolicy, _ *string) (service.SchedulePreview, error) {
	p.got, p.task, p.policy = s, task, policy
	return p.res, p.err
}

func body(t *testing.T, raw string) *gen.Schedule {
	t.Helper()
	var s gen.Schedule
	require.NoError(t, json.Unmarshal([]byte(raw), &s))
	return &s
}

func day(t *testing.T, s string) schedule.Date {
	t.Helper()
	d, err := schedule.ParseDate(s)
	require.NoError(t, err)
	return d
}

// Every shape of the contract's schedule maps onto the engine's.
func TestPreviewScheduleMapsEveryPattern(t *testing.T) {
	monday, last := time.Monday, schedule.Last
	tests := []struct {
		name string
		raw  string
		want schedule.Schedule
	}{
		{"one-off on a day", `{"kind":"oneOff","when":{"mode":"scheduledDay","date":"2026-12-12"}}`,
			schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: day(t, "2026-12-12")}}},
		{"one-off by a deadline", `{"kind":"oneOff","when":{"mode":"deadline","date":"2027-03-14"}}`,
			schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.Deadline, Date: day(t, "2027-03-14")}}},
		{"one-off whenever", `{"kind":"oneOff","when":{"mode":"noDate"}}`,
			schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}},
		{"after completion", `{"kind":"afterCompletion","every":2,"unit":"weeks","firstDue":"2026-12-07"}`,
			schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
				Interval: schedule.Interval{Every: 2, Unit: schedule.Weeks}, FirstDue: day(t, "2026-12-07")}}},
		{"after completion with an end", `{"kind":"afterCompletion","every":1,"unit":"years","firstDue":"2026-12-07","end":"2030-01-01"}`,
			schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
				Interval: schedule.Interval{Every: 1, Unit: schedule.Years}, FirstDue: day(t, "2026-12-07"), End: day(t, "2030-01-01")}}},
		{"calendar interval", `{"kind":"calendar","from":"2026-03-01","rule":{"pattern":"interval","every":3,"unit":"days"}}`,
			schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
				Pattern: schedule.EveryInterval, Every: 3, Unit: schedule.Days, From: day(t, "2026-03-01")}}},
		{"calendar months", `{"kind":"calendar","from":"2026-03-01","rule":{"pattern":"interval","every":1,"unit":"months"}}`,
			schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
				Pattern: schedule.EveryInterval, Every: 1, Unit: schedule.Months, From: day(t, "2026-03-01")}}},
		{"calendar weekdays", `{"kind":"calendar","from":"2026-11-30","end":"2027-06-30","rule":{"pattern":"weekdays","every":1,"weekdays":["monday","tuesday","wednesday","thursday","friday","saturday","sunday"]}}`,
			schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
				Pattern: schedule.ChosenWeekdays, Every: 1, From: day(t, "2026-11-30"), End: day(t, "2027-06-30"),
				Weekdays: []time.Weekday{time.Monday, time.Tuesday, time.Wednesday, time.Thursday, time.Friday, time.Saturday, time.Sunday}}}},
		{"calendar day of month", `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"dayOfMonth","every":2,"day":31}}`,
			schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
				Pattern: schedule.DayOfMonth, Every: 2, DayOfMonth: 31, From: day(t, "2026-12-01")}}},
		{"calendar first Monday", `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"nthWeekday","every":1,"ordinal":"first","weekday":"monday"}}`,
			schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
				Pattern: schedule.NthWeekday, Every: 1, Ordinal: 1, Weekday: &monday, From: day(t, "2026-12-01")}}},
		{"calendar last Monday", `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"nthWeekday","every":1,"ordinal":"last","weekday":"monday"}}`,
			schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
				Pattern: schedule.NthWeekday, Every: 1, Ordinal: last, Weekday: &monday, From: day(t, "2026-12-01")}}},
		// Values the contract refuses map to what the engine refuses.
		// An integer written with a zero fraction is an integer.
		{"after completion, every 1.0", `{"kind":"afterCompletion","every":1.0,"unit":"days","firstDue":"2026-12-05"}`,
			schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
				Interval: schedule.Interval{Every: 1, Unit: schedule.Days}, FirstDue: day(t, "2026-12-05")}}},
		{"day 31.0 and every 2e0", `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"dayOfMonth","every":2e0,"day":31.0}}`,
			schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
				Pattern: schedule.DayOfMonth, Every: 2, DayOfMonth: 31, From: day(t, "2026-12-01")}}},
		{"unknown unit", `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"interval","every":1,"unit":"hours"}}`,
			schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{Pattern: schedule.EveryInterval, Every: 1, From: day(t, "2026-12-01")}}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			p := &recordingPreviewer{}
			_, err := handler.New(nil, p, nil, nil).PreviewSchedule(t.Context(), gen.PreviewScheduleRequestObject{Body: body(t, tt.raw)})
			require.NoError(t, err)
			assert.Equal(t, tt.want, p.got)
		})
	}

	// An unknown weekday or ordinal is one the engine refuses.
	p := &recordingPreviewer{}
	_, err := handler.New(nil, p, nil, nil).PreviewSchedule(t.Context(), gen.PreviewScheduleRequestObject{
		Body: body(t, `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"nthWeekday","every":1,"ordinal":"fifth","weekday":"someday"}}`)})
	require.NoError(t, err)
	assert.Error(t, p.got.Validate())
}

// With taskId, the preview is the one of an edit of that task; a task that
// is not the household's is 404 task_not_found.
func TestPreviewScheduleOfATask(t *testing.T) {
	task := uuid.New()
	p := &recordingPreviewer{res: service.SchedulePreview{Sentence: "Once.", NextDates: []schedule.Date{day(t, "2026-12-01")}}}
	resp, err := handler.New(nil, p, nil, nil).PreviewSchedule(t.Context(), gen.PreviewScheduleRequestObject{
		Params: gen.PreviewScheduleParams{TaskId: &task}, Body: body(t, `{"kind":"oneOff","when":{"mode":"scheduledDay","date":"2026-12-01"}}`)})
	require.NoError(t, err)
	assert.IsType(t, gen.PreviewSchedule200JSONResponse{}, resp)
	assert.Equal(t, task, p.task, "the edit's preview, for that task")
	assert.Equal(t, schedule.OneOffKind, p.got.Kind)
	assert.Zero(t, p.policy, "no miss policy given: the task's own")

	// The miss policy the edit would give is passed on; without taskId it
	// has no task to apply to, and the new task's preview is asked.
	for value, want := range map[gen.MissPolicy]schedule.MissPolicy{gen.AutoDiscard: schedule.AutoDiscard, gen.StaysUntilHandled: schedule.StaysUntilHandled} {
		p = &recordingPreviewer{}
		_, err = handler.New(nil, p, nil, nil).PreviewSchedule(t.Context(), gen.PreviewScheduleRequestObject{
			Params: gen.PreviewScheduleParams{TaskId: &task, MissPolicy: &value}, Body: body(t, `{"kind":"oneOff","when":{"mode":"noDate"}}`)})
		require.NoError(t, err)
		assert.Equal(t, want, p.policy, string(value))
		assert.Equal(t, task, p.task)
	}
	autoDiscard := gen.AutoDiscard
	p = &recordingPreviewer{}
	_, err = handler.New(nil, p, nil, nil).PreviewSchedule(t.Context(), gen.PreviewScheduleRequestObject{
		Params: gen.PreviewScheduleParams{MissPolicy: &autoDiscard}, Body: body(t, `{"kind":"oneOff","when":{"mode":"noDate"}}`)})
	require.NoError(t, err)
	assert.Equal(t, uuid.Nil, p.task, "a new task's preview")
	assert.Zero(t, p.policy)

	ctx, logs := logtest.Context(t, t.Context())
	p = &recordingPreviewer{err: service.ErrTaskNotFound}
	resp, err = handler.New(nil, p, nil, nil).PreviewSchedule(ctx, gen.PreviewScheduleRequestObject{
		Params: gen.PreviewScheduleParams{TaskId: &task}, Body: body(t, `{"kind":"oneOff","when":{"mode":"noDate"}}`)})
	require.NoError(t, err)
	nf, ok := resp.(gen.PreviewSchedule404JSONResponse)
	require.True(t, ok, "unexpected response %#v", resp)
	assert.Equal(t, "task_not_found", nf.Code)
	assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorTaskNotFound, nil), nf.Message)
	assert.Len(t, logs.Find("request refused"), 1)
}

func TestPreviewScheduleAnswer(t *testing.T) {
	p := &recordingPreviewer{res: service.SchedulePreview{
		Sentence:  "Monday and Thursday, every week.",
		Note:      "Fixed to the calendar.",
		NextDates: []schedule.Date{day(t, "2026-12-07"), day(t, "2026-12-10")},
	}}
	resp, err := handler.New(nil, p, nil, nil).PreviewSchedule(t.Context(), gen.PreviewScheduleRequestObject{Body: body(t, `{"kind":"oneOff","when":{"mode":"noDate"}}`)})
	require.NoError(t, err)
	ok, isOK := resp.(gen.PreviewSchedule200JSONResponse)
	require.True(t, isOK, "unexpected response %#v", resp)
	out, err := json.Marshal(ok)
	require.NoError(t, err)
	assert.JSONEq(t, `{"sentence":"Monday and Thursday, every week.","note":"Fixed to the calendar.","nextDates":["2026-12-07","2026-12-10"]}`, string(out))

	// No note: the property is absent. No dates: an empty list, not null.
	p.res = service.SchedulePreview{Sentence: "Once."}
	resp, err = handler.New(nil, p, nil, nil).PreviewSchedule(t.Context(), gen.PreviewScheduleRequestObject{Body: body(t, `{"kind":"oneOff","when":{"mode":"noDate"}}`)})
	require.NoError(t, err)
	out, err = json.Marshal(resp)
	require.NoError(t, err)
	assert.JSONEq(t, `{"sentence":"Once.","nextDates":[]}`, string(out))
}

func TestPreviewScheduleInvalid(t *testing.T) {
	refused := &schedule.ValidationError{Field: "calendar.weekdays", Reason: schedule.WeekdaysEmpty}
	p := &recordingPreviewer{err: refused}
	for _, lang := range i18n.Supported() {
		ctx := i18n.WithLanguage(t.Context(), lang)
		resp, err := handler.New(nil, p, nil, nil).PreviewSchedule(ctx, gen.PreviewScheduleRequestObject{Body: body(t, `{"kind":"oneOff","when":{"mode":"noDate"}}`)})
		require.NoError(t, err)
		assert.Equal(t, gen.PreviewSchedule422JSONResponse{Code: "invalid_schedule", Message: refused.Message(lang), Field: &refused.Field}, resp, lang.String())
	}
}

func TestPreviewScheduleFailure(t *testing.T) {
	boom := errors.New("boom")
	_, err := handler.New(nil, &recordingPreviewer{err: boom}, nil, nil).PreviewSchedule(t.Context(), gen.PreviewScheduleRequestObject{Body: body(t, `{"kind":"oneOff","when":{"mode":"noDate"}}`)})
	assert.ErrorIs(t, err, boom, "anything else is the pipeline's internal error")
}

// A body the handler cannot map is a contract break (400), never a domain
// refusal (422) about an unrelated reason, and never reaches the engine.
func TestPreviewScheduleUndecodable(t *testing.T) {
	for name, raw := range map[string]string{
		"unknown kind":          `{"kind":"sometimes"}`,
		"fractional every":      `{"kind":"afterCompletion","every":1.5,"unit":"days","firstDue":"2026-12-05"}`,
		"unknown calendar rule": `{"kind":"calendar","from":"2026-12-01","rule":{"pattern":"hourly"}}`,
		"unknown one-off mode":  `{"kind":"oneOff","when":{"mode":"someday"}}`,
		"every out of range":    `{"kind":"afterCompletion","every":1e30,"unit":"days","firstDue":"2026-12-05"}`,
	} {
		t.Run(name, func(t *testing.T) {
			p := &recordingPreviewer{}
			for _, lang := range i18n.Supported() {
				ctx, rec := logtest.Context(t, i18n.WithLanguage(t.Context(), lang))
				resp, err := handler.New(nil, p, nil, nil).PreviewSchedule(ctx, gen.PreviewScheduleRequestObject{Body: body(t, raw)})
				require.NoError(t, err)
				assert.Equal(t, gen.PreviewSchedule400JSONResponse{
					Code:    "invalid_request",
					Message: i18n.Render(lang, i18n.ErrorInvalidRequestBodyUndecodable, nil),
				}, resp, lang.String())
				// Refused once, at Warn, in English, without the body.
				line := rec.One("request refused")
				assert.Equal(t, "WARN", line.Level)
				assert.Equal(t, "body_decode", line.Str(observability.KeyRule))
				assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorInvalidRequestBodyUndecodable, nil), line.Str(observability.KeyReason))
				assert.NotContains(t, rec.Text(), raw)
			}
			assert.Equal(t, schedule.Schedule{}, p.got, "the engine is not asked")
		})
	}
}
