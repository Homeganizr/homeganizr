package service

import (
	"context"
	"log/slog"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
)

// Log keys of the schedule preview's decision line.
const (
	keyKind     = "kind"     // the schedule's kind
	keyPattern  = "pattern"  // the calendar rule's pattern
	keyLanguage = "language" // the language the sentence was written in
)

// PreviewDates is how many upcoming dates a schedule preview lists: the task
// editor's "next three dates".
const PreviewDates = 3

// SchedulePreview is what the task editor shows under the schedule fields.
type SchedulePreview struct {
	Sentence  string          // the schedule restated, in the request's language
	Note      string          // the secondary line, or "" when there is none
	NextDates []schedule.Date // up to PreviewDates dates, soonest first
}

// ScheduleService previews schedules. It holds no state and reads nothing
// from storage: the scheduling engine does the work.
type ScheduleService struct {
	now func() time.Time
}

// NewScheduleService returns the service, reading the current time from now
// (time.Now in production, a fixed clock in tests).
func NewScheduleService(now func() time.Time) *ScheduleService {
	return &ScheduleService{now: now}
}

// Preview restates s in the context's language and lists its next dates as
// they would be if a task with this schedule were created today, with the
// default miss policy for its kind. Nothing is saved.
//
// A schedule the engine refuses, now or on today's date (a date in the past,
// an end date before any date of the rule), returns its
// *schedule.ValidationError.
func (s *ScheduleService) Preview(ctx context.Context, sch schedule.Schedule) (SchedulePreview, error) {
	today := s.today()
	task := schedule.Task{Schedule: sch, Policy: schedule.DefaultMissPolicy(sch.Kind)}
	dates, err := schedule.Preview(task, today, PreviewDates)
	if err != nil {
		return SchedulePreview{}, err
	}
	lang := i18n.Language(ctx)
	sentence, err := schedule.Describe(sch, lang)
	if err != nil {
		return SchedulePreview{}, err
	}
	note, err := schedule.Note(sch, lang)
	if err != nil {
		return SchedulePreview{}, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelDebug, "schedule previewed",
		slog.String(keyKind, sch.Kind.String()), slog.String(keyPattern, sch.Calendar.Pattern.String()),
		slog.Int(observability.KeyCount, len(dates)), slog.String(keyLanguage, lang.String()))
	return SchedulePreview{Sentence: sentence, Note: note, NextDates: dates}, nil
}

// today is the date the preview counts from. For now it is the server's
// current date in the server's time zone; once households exist it becomes
// the household's current date, in the household's time zone.
func (s *ScheduleService) today() schedule.Date {
	t := s.now()
	return schedule.Date{Year: t.Year(), Month: t.Month(), Day: t.Day()}
}
