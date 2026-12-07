package handler

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"strconv"
	"time"

	"github.com/google/uuid"
	openapi_types "github.com/oapi-codegen/runtime/types"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// SchedulePreviewer is what the handler needs from the schedule service.
type SchedulePreviewer interface {
	// Preview and PreviewEdit take the time of day as sent (HH:MM; nil for
	// none).
	Preview(ctx context.Context, s schedule.Schedule, timeOfDay *string) (service.SchedulePreview, error)
	PreviewEdit(ctx context.Context, taskID uuid.UUID, s schedule.Schedule, policy schedule.MissPolicy, timeOfDay *string) (service.SchedulePreview, error)
}

// codeInvalidSchedule is the error code of a schedule the engine refuses.
const codeInvalidSchedule = "invalid_schedule"

// codeInvalidRequest is the error code of a request that breaks the contract.
const codeInvalidRequest = "invalid_request"

// PreviewSchedule restates a schedule and lists its next dates, in the
// request's language.
func (h *Handler) PreviewSchedule(ctx context.Context, req gen.PreviewScheduleRequestObject) (gen.PreviewScheduleResponseObject, error) {
	var body gen.Schedule
	if req.Body != nil {
		body = *req.Body
	}
	parsed, err := scheduleFromAPI(body)
	if err != nil {
		// The contract's validation passed, yet the body does not map: it is
		// still a request that breaks the contract, never a domain refusal.
		// The mapping error can quote the body: it is not logged.
		observability.Refused(ctx, http.StatusBadRequest, "body_decode", "", i18n.Render(i18n.English, i18n.ErrorInvalidRequestBodyUndecodable, nil))
		return gen.PreviewSchedule400JSONResponse{
			Code:    codeInvalidRequest,
			Message: i18n.RenderContext(ctx, i18n.ErrorInvalidRequestBodyUndecodable, nil),
		}, nil
	}
	var p service.SchedulePreview
	if req.Params.TaskId != nil {
		// The policy the edit would give; left out, the task's own. A new
		// task's dates do not depend on it (see the service's Preview).
		var policy schedule.MissPolicy
		if req.Params.MissPolicy != nil {
			policy = missPolicyFromAPI(*req.Params.MissPolicy)
		}
		p, err = h.schedules.PreviewEdit(ctx, *req.Params.TaskId, parsed, policy, req.Params.TimeOfDay)
	} else {
		p, err = h.schedules.Preview(ctx, parsed, req.Params.TimeOfDay)
	}
	if errors.Is(err, service.ErrTaskNotFound) {
		return gen.PreviewSchedule404JSONResponse{TaskNotFoundJSONResponse: gen.TaskNotFoundJSONResponse(refuse(ctx, taskNotFound()))}, nil
	}
	if r, ok := timeOfDayRefusal(err, "timeOfDay"); ok {
		return gen.PreviewSchedule422JSONResponse(refuse(ctx, r)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.PreviewSchedule429JSONResponse{TooManyRequestsJSONResponse: gen.TooManyRequestsJSONResponse{
			Body:    refuse(ctx, refusal{status: http.StatusTooManyRequests, code: codeTooManyRequests, id: i18n.ErrorTooManyRequests}),
			Headers: gen.TooManyRequestsResponseHeaders{RetryAfter: retryAfter(tooMany.RetryAfter)},
		}}, nil
	}
	var invalid *schedule.ValidationError
	if errors.As(err, &invalid) {
		// A refusal: logged once, here, with the engine's field path and its
		// stable reason, never the values the client sent.
		observability.Refused(ctx, http.StatusUnprocessableEntity, codeInvalidSchedule, invalid.Field, string(invalid.Reason))
		return gen.PreviewSchedule422JSONResponse{
			Code:    codeInvalidSchedule,
			Message: invalid.Message(i18n.Language(ctx)),
		}, nil
	}
	if err != nil {
		return nil, err
	}
	out := gen.PreviewSchedule200JSONResponse{Sentence: p.Sentence, NextDates: make([]openapi_types.Date, 0, len(p.NextDates))}
	if p.Note != "" {
		out.Note = &p.Note
	}
	for _, d := range p.NextDates {
		out.NextDates = append(out.NextDates, dateToAPI(d))
	}
	return out, nil
}

// scheduleFromAPI maps the contract's schedule onto the engine's. A value the
// engine does not know but the contract allows (an unit it cannot place) maps
// to the engine's invalid zero value, so the engine stays the one place that
// judges a schedule and says why it is refused. A body that cannot be decoded
// is an error, never silently an empty schedule.
//
// A JSON number with a zero fraction ("every": 1.0) is a valid integer in the
// contract, and so is accepted here.
func scheduleFromAPI(in gen.Schedule) (schedule.Schedule, error) {
	out, err := decodeSchedule(in)
	if err == nil {
		return out, nil
	}
	raw, merr := in.MarshalJSON()
	if merr != nil {
		return schedule.Schedule{}, err
	}
	whole, ok := wholeNumbers(raw)
	if !ok {
		return schedule.Schedule{}, err
	}
	var again gen.Schedule
	if uerr := again.UnmarshalJSON(whole); uerr != nil {
		return schedule.Schedule{}, err
	}
	return decodeSchedule(again)
}

// wholeNumbers rewrites every JSON number that has a zero fraction ("1.0",
// "3e0") as a plain integer, and reports whether it changed anything.
func wholeNumbers(raw []byte) ([]byte, bool) {
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	var v any
	if err := dec.Decode(&v); err != nil {
		return nil, false
	}
	changed := false
	var walk func(v any) any
	walk = func(v any) any {
		switch x := v.(type) {
		case map[string]any:
			for k, e := range x {
				x[k] = walk(e)
			}
		case []any:
			for i, e := range x {
				x[i] = walk(e)
			}
		case json.Number:
			if _, err := strconv.ParseInt(string(x), 10, 64); err == nil {
				return x
			}
			f, err := strconv.ParseFloat(string(x), 64)
			if err == nil && f == math.Trunc(f) && math.Abs(f) < 1e15 {
				changed = true
				return json.Number(strconv.FormatInt(int64(f), 10))
			}
		}
		return v
	}
	out, err := json.Marshal(walk(v))
	if err != nil || !changed {
		return nil, false
	}
	return out, true
}

func decodeSchedule(in gen.Schedule) (schedule.Schedule, error) {
	v, err := in.ValueByDiscriminator()
	if err != nil {
		return schedule.Schedule{}, err
	}
	switch s := v.(type) {
	case gen.OneOffSchedule:
		o, err := oneOffFromAPI(s.When)
		if err != nil {
			return schedule.Schedule{}, err
		}
		return schedule.Schedule{Kind: schedule.OneOffKind, OneOff: o}, nil
	case gen.AfterCompletionSchedule:
		return schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
			Interval: schedule.Interval{Every: s.Every, Unit: unitFromAPI(s.Unit)},
			FirstDue: dateFromAPI(s.FirstDue),
			End:      optionalDateFromAPI(s.End),
		}}, nil
	case gen.CalendarSchedule:
		c, err := calendarRuleFromAPI(s.Rule)
		if err != nil {
			return schedule.Schedule{}, err
		}
		c.From = dateFromAPI(s.From)
		c.End = optionalDateFromAPI(s.End)
		return schedule.Schedule{Kind: schedule.CalendarKind, Calendar: c}, nil
	}
	return schedule.Schedule{}, errors.New("unmapped schedule kind")
}

func oneOffFromAPI(in gen.OneOffWhen) (schedule.OneOff, error) {
	v, err := in.ValueByDiscriminator()
	if err != nil {
		return schedule.OneOff{}, err
	}
	switch w := v.(type) {
	case gen.OneOffOnDay:
		return schedule.OneOff{Mode: schedule.ScheduledDay, Date: dateFromAPI(w.Date)}, nil
	case gen.OneOffByDeadline:
		return schedule.OneOff{Mode: schedule.Deadline, Date: dateFromAPI(w.Date)}, nil
	case gen.OneOffNoDate:
		return schedule.OneOff{Mode: schedule.NoDate}, nil
	}
	return schedule.OneOff{}, errors.New("unmapped one-off mode")
}

func calendarRuleFromAPI(in gen.CalendarRule) (schedule.Calendar, error) {
	v, err := in.ValueByDiscriminator()
	if err != nil {
		return schedule.Calendar{}, err
	}
	switch r := v.(type) {
	case gen.IntervalRule:
		return schedule.Calendar{Pattern: schedule.EveryInterval, Every: r.Every, Unit: unitFromAPI(r.Unit)}, nil
	case gen.WeekdaysRule:
		ws := make([]time.Weekday, len(r.Weekdays))
		for i, w := range r.Weekdays {
			ws[i] = weekdayFromAPI(w)
		}
		return schedule.Calendar{Pattern: schedule.ChosenWeekdays, Every: r.Every, Weekdays: ws}, nil
	case gen.DayOfMonthRule:
		return schedule.Calendar{Pattern: schedule.DayOfMonth, Every: r.Every, DayOfMonth: r.Day}, nil
	case gen.NthWeekdayRule:
		w := weekdayFromAPI(r.Weekday)
		return schedule.Calendar{Pattern: schedule.NthWeekday, Every: r.Every, Ordinal: ordinalFromAPI(r.Ordinal), Weekday: &w}, nil
	}
	return schedule.Calendar{}, errors.New("unmapped calendar pattern")
}

func unitFromAPI(u gen.IntervalUnit) schedule.Unit {
	switch u {
	case gen.Days:
		return schedule.Days
	case gen.Weeks:
		return schedule.Weeks
	case gen.Months:
		return schedule.Months
	case gen.Years:
		return schedule.Years
	}
	return 0
}

// noWeekday is outside time.Weekday's range, so the engine refuses it.
const noWeekday = time.Weekday(-1)

func weekdayFromAPI(w gen.Weekday) time.Weekday {
	switch w {
	case gen.Monday:
		return time.Monday
	case gen.Tuesday:
		return time.Tuesday
	case gen.Wednesday:
		return time.Wednesday
	case gen.Thursday:
		return time.Thursday
	case gen.Friday:
		return time.Friday
	case gen.Saturday:
		return time.Saturday
	case gen.Sunday:
		return time.Sunday
	}
	return noWeekday
}

func ordinalFromAPI(o gen.NthWeekdayRuleOrdinal) int {
	switch o {
	case gen.First:
		return 1
	case gen.Second:
		return 2
	case gen.Third:
		return 3
	case gen.Fourth:
		return 4
	case gen.Last:
		return schedule.Last
	}
	return 0
}

// dateFromAPI keeps the calendar day of a contract date. The engine checks
// that it is a real date in its range.
func dateFromAPI(d openapi_types.Date) schedule.Date {
	return schedule.Date{Year: d.Year(), Month: d.Month(), Day: d.Day()}
}

func optionalDateFromAPI(d *openapi_types.Date) schedule.Date {
	if d == nil {
		return schedule.Date{}
	}
	return dateFromAPI(*d)
}

func dateToAPI(d schedule.Date) openapi_types.Date {
	return openapi_types.Date{Time: time.Date(d.Year, d.Month, d.Day, 0, 0, 0, 0, time.UTC)}
}
