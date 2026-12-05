package handler

import (
	"context"
	"errors"
	"net/http"
	"time"

	openapi_types "github.com/oapi-codegen/runtime/types"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// SchedulePreviewer is what the handler needs from the schedule service.
type SchedulePreviewer interface {
	Preview(ctx context.Context, s schedule.Schedule) (service.SchedulePreview, error)
}

// codeInvalidSchedule is the error code of a schedule the engine refuses.
const codeInvalidSchedule = "invalid_schedule"

// PreviewSchedule restates a schedule and lists its next dates, in the
// request's language.
func (h *Handler) PreviewSchedule(ctx context.Context, req gen.PreviewScheduleRequestObject) (gen.PreviewScheduleResponseObject, error) {
	var body gen.Schedule
	if req.Body != nil {
		body = *req.Body
	}
	p, err := h.schedules.Preview(ctx, scheduleFromAPI(body))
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

// scheduleFromAPI maps the contract's schedule onto the engine's. It never
// fails: a value the engine does not know (which the contract's validation
// already refuses) maps to the engine's invalid zero value, so the engine
// stays the one place that judges a schedule and says why it is refused.
func scheduleFromAPI(in gen.Schedule) schedule.Schedule {
	v, err := in.ValueByDiscriminator()
	if err != nil {
		return schedule.Schedule{}
	}
	switch s := v.(type) {
	case gen.OneOffSchedule:
		return schedule.Schedule{Kind: schedule.OneOffKind, OneOff: oneOffFromAPI(s.When)}
	case gen.AfterCompletionSchedule:
		return schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
			Interval: schedule.Interval{Every: s.Every, Unit: unitFromAPI(s.Unit)},
			FirstDue: dateFromAPI(s.FirstDue),
			End:      optionalDateFromAPI(s.End),
		}}
	case gen.CalendarSchedule:
		c := calendarRuleFromAPI(s.Rule)
		c.From = dateFromAPI(s.From)
		c.End = optionalDateFromAPI(s.End)
		return schedule.Schedule{Kind: schedule.CalendarKind, Calendar: c}
	}
	return schedule.Schedule{}
}

func oneOffFromAPI(in gen.OneOffWhen) schedule.OneOff {
	v, err := in.ValueByDiscriminator()
	if err != nil {
		return schedule.OneOff{}
	}
	switch w := v.(type) {
	case gen.OneOffOnDay:
		return schedule.OneOff{Mode: schedule.ScheduledDay, Date: dateFromAPI(w.Date)}
	case gen.OneOffByDeadline:
		return schedule.OneOff{Mode: schedule.Deadline, Date: dateFromAPI(w.Date)}
	case gen.OneOffNoDate:
		return schedule.OneOff{Mode: schedule.NoDate}
	}
	return schedule.OneOff{}
}

func calendarRuleFromAPI(in gen.CalendarRule) schedule.Calendar {
	v, err := in.ValueByDiscriminator()
	if err != nil {
		return schedule.Calendar{}
	}
	switch r := v.(type) {
	case gen.IntervalRule:
		return schedule.Calendar{Pattern: schedule.EveryInterval, Every: r.Every, Unit: unitFromAPI(r.Unit)}
	case gen.WeekdaysRule:
		ws := make([]time.Weekday, len(r.Weekdays))
		for i, w := range r.Weekdays {
			ws[i] = weekdayFromAPI(w)
		}
		return schedule.Calendar{Pattern: schedule.ChosenWeekdays, Every: r.Every, Weekdays: ws}
	case gen.DayOfMonthRule:
		return schedule.Calendar{Pattern: schedule.DayOfMonth, Every: r.Every, DayOfMonth: r.Day}
	case gen.NthWeekdayRule:
		w := weekdayFromAPI(r.Weekday)
		return schedule.Calendar{Pattern: schedule.NthWeekday, Every: r.Every, Ordinal: ordinalFromAPI(r.Ordinal), Weekday: &w}
	}
	return schedule.Calendar{}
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
