package service

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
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
	// tasks and occurrences read the task an edit previews (PreviewEdit).
	tasks       store.TaskRepository
	occurrences store.OccurrenceRepository
}

// NewScheduleService returns the service, reading the current time from now
// (time.Now in production, a fixed clock in tests), the household from
// households through the household transactor tx, and limiting each member
// with limiter.
func NewScheduleService(now func() time.Time, households store.HouseholdRepository, tx Transactor, limiter *MemberLimiter) *ScheduleService {
	return &ScheduleService{now: now, households: households, tx: tx, limiter: limiter}
}

// WithTasks lets the service preview the edit of a stored task
// (PreviewEdit), reading it from tasks and its open occurrence from
// occurrences. It returns s.
func (s *ScheduleService) WithTasks(tasks store.TaskRepository, occurrences store.OccurrenceRepository) *ScheduleService {
	s.tasks, s.occurrences = tasks, occurrences
	return s
}

// errNoTaskRepositories: PreviewEdit was called on a service built without
// WithTasks, a wiring mistake.
var errNoTaskRepositories = errors.New("the schedule service cannot read tasks")

// Preview restates s in the context's language and lists its next dates as
// they would be if a task with this schedule were created today. With a
// time of day (timeOfDay, HH:MM; nil for none), the sentence gives it in
// the member's time format; it does not change the dates. One that is not a
// time is ErrInvalidTimeOfDay, and one given to a one-off schedule with no
// date is ErrTimeOfDayUndated. The miss policy does not change the dates
// (a new task's first date is today or later, which no policy closes), so
// the default of the kind is used. Nothing is saved.
//
// A schedule the engine refuses, now or on today's date (a date in the past,
// an end date before any date of the rule), returns its
// *schedule.ValidationError. A member who asks too often gets a
// *TooManyError.
func (s *ScheduleService) Preview(ctx context.Context, sch schedule.Schedule, timeOfDay *string) (SchedulePreview, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return SchedulePreview{}, errNotSignedIn
	}
	if allowed, retry := s.limiter.Allow(id.MemberID); !allowed {
		return SchedulePreview{}, &TooManyError{Limit: LimitPreview, RetryAfter: retry}
	}
	at, err := cleanTimeOfDay(timeOfDay, sch)
	if err != nil {
		return SchedulePreview{}, err
	}
	today, err := s.today(ctx)
	if err != nil {
		return SchedulePreview{}, err
	}
	sch, err = schedule.ResolveNewSchedule(sch, today)
	if err != nil {
		return SchedulePreview{}, err
	}
	task := schedule.Task{Schedule: sch, Policy: schedule.DefaultMissPolicy(sch.Kind)}
	dates, err := schedule.Preview(task, today, PreviewDates)
	if err != nil {
		return SchedulePreview{}, err
	}
	return s.describe(ctx, id, sch, at, dates)
}

// PreviewEdit is Preview for the edit of an existing task: the dates are the
// ones saving sch on the task would give (the engine's PreviewEdit, with the
// stored task and its open occurrence). An unchanged schedule is not checked
// against today again, so a task whose date has passed is not refused as
// being in the past; changing only the interval or the end date of a task
// that repeats after completion keeps its open occurrence's date first; any
// other change starts anew from today, with Create's date rules. A task that
// is not the household's is ErrTaskNotFound. policy is the miss policy the
// edit would give the task (zero: the one it has); switching to auto-discard
// expires an occurrence whose day has passed, as saving would. The sentence
// and the note are Preview's, with the time of day given (the task's own
// is not used: an edit sends the time it will save).
func (s *ScheduleService) PreviewEdit(ctx context.Context, taskID uuid.UUID, sch schedule.Schedule, policy schedule.MissPolicy, timeOfDay *string) (SchedulePreview, error) {
	id, ok := auth.From(ctx)
	if !ok {
		return SchedulePreview{}, errNotSignedIn
	}
	if allowed, retry := s.limiter.Allow(id.MemberID); !allowed {
		return SchedulePreview{}, &TooManyError{Limit: LimitPreview, RetryAfter: retry}
	}
	if s.tasks == nil || s.occurrences == nil {
		return SchedulePreview{}, errNoTaskRepositories
	}
	at, err := cleanTimeOfDay(timeOfDay, sch)
	if err != nil {
		return SchedulePreview{}, err
	}
	var today schedule.Date
	var stored store.Task
	var open *schedule.Occurrence
	err = s.tx.Do(ctx, func(ctx context.Context) error {
		h, err := s.households.Get(ctx)
		if err != nil {
			return err
		}
		if today, err = householdToday(h, s.now()); err != nil {
			return err
		}
		stored, err = s.tasks.Get(ctx, taskID)
		if errors.Is(err, store.ErrNotFound) {
			return ErrTaskNotFound
		}
		if err != nil {
			return err
		}
		switch o, err := s.occurrences.GetOpen(ctx, taskID); {
		case err == nil:
			open = &schedule.Occurrence{Due: o.Due}
		case !errors.Is(err, store.ErrNotFound):
			return err
		}
		return nil
	})
	if err != nil {
		return SchedulePreview{}, err
	}
	updated := stored
	updated.Schedule = sch
	if policy != 0 {
		updated.Policy = policy
	}
	dates, err := schedule.PreviewEdit(engineTask(stored), open, engineTask(updated), today, PreviewDates)
	if err != nil {
		return SchedulePreview{}, err
	}
	return s.describe(ctx, id, sch, at, dates)
}

// describe restates sch, with the time of day at (zero for none), in the
// context's language and the member's time format, beside its dates, and
// logs the decision.
func (s *ScheduleService) describe(ctx context.Context, id auth.Identity, sch schedule.Schedule, at schedule.TimeOfDay, dates []schedule.Date) (SchedulePreview, error) {
	lang := i18n.Language(ctx)
	sentence, err := schedule.DescribeAt(sch, at, timeFormatFor(id.TimeFormat, lang.String()), lang)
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
	today, _, err := householdDay(h, now)
	return today, err
}
