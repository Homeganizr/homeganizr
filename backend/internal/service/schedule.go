package service

import (
	"context"
	"fmt"
	"log/slog"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store"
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

// ScheduleService previews schedules. The scheduling engine does the work;
// the service reads the household's time zone, which decides what "today"
// is, and limits how often a member may ask.
type ScheduleService struct {
	now        func() time.Time
	households store.HouseholdRepository
	tx         Transactor
	limiter    *MemberLimiter
}

// NewScheduleService returns the service, reading the current time from now
// (time.Now in production, a fixed clock in tests), the household from
// households through the household transactor tx, and limiting each member
// with limiter.
func NewScheduleService(now func() time.Time, households store.HouseholdRepository, tx Transactor, limiter *MemberLimiter) *ScheduleService {
	return &ScheduleService{now: now, households: households, tx: tx, limiter: limiter}
}

// Preview restates s in the context's language and lists its next dates as
// they would be if a task with this schedule were created today, with the
// default miss policy for its kind. Nothing is saved.
//
// A schedule the engine refuses, now or on today's date (a date in the past,
// an end date before any date of the rule), returns its
// *schedule.ValidationError. A member who asks too often gets a
// *TooManyError.
func (s *ScheduleService) Preview(ctx context.Context, sch schedule.Schedule) (SchedulePreview, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return SchedulePreview{}, errNotSignedIn
	}
	if allowed, retry := s.limiter.Allow(id.MemberID); !allowed {
		return SchedulePreview{}, &TooManyError{Limit: LimitPreview, RetryAfter: retry}
	}
	today, err := s.today(ctx)
	if err != nil {
		return SchedulePreview{}, err
	}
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

// today is the date the preview counts from: the current date in the
// household's time zone.
func (s *ScheduleService) today(ctx context.Context) (schedule.Date, error) {
	var h store.Household
	err := s.tx.Do(ctx, func(ctx context.Context) error {
		var err error
		h, err = s.households.Get(ctx)
		return err
	})
	if err != nil {
		return schedule.Date{}, err
	}
	return householdToday(h, s.now())
}

// householdToday is the date at now in the household's time zone: what
// "today" is for it.
func householdToday(h store.Household, now time.Time) (schedule.Date, error) {
	loc, err := time.LoadLocation(h.TimeZone)
	if err != nil {
		return schedule.Date{}, fmt.Errorf("load the household's time zone: %w", err)
	}
	t := now.In(loc)
	return schedule.Date{Year: t.Year(), Month: t.Month(), Day: t.Day()}, nil
}
