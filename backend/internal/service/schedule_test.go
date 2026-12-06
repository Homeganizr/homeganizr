package service_test

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// fixedClock is Saturday 5 December 2026, late in the evening in the
// server's zone: the preview counts from that day, in that zone.
func fixedClock() time.Time { return time.Date(2026, 12, 5, 23, 30, 0, 0, time.Local) }

func date(t *testing.T, s string) schedule.Date {
	t.Helper()
	d, err := schedule.ParseDate(s)
	require.NoError(t, err)
	return d
}

func TestSchedulePreview(t *testing.T) {
	svc := service.NewScheduleService(fixedClock)
	thursday := time.Thursday
	s := schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
		Pattern: schedule.ChosenWeekdays, Every: 1, Weekdays: []time.Weekday{thursday, time.Monday}, From: date(t, "2026-11-30"),
	}}

	got, err := svc.Preview(t.Context(), s)
	require.NoError(t, err)
	assert.Equal(t, "Monday and Thursday, every week.", got.Sentence)
	assert.Equal(t, "Counted from Monday 30 November 2026. Fixed to the calendar: doing it early or late never moves the next one.", got.Note)
	assert.Equal(t, []schedule.Date{date(t, "2026-12-07"), date(t, "2026-12-10"), date(t, "2026-12-14")}, got.NextDates,
		"three dates from today, the clock's day")

	// The language comes from the context.
	fr := i18n.WithLanguage(t.Context(), i18n.French)
	got, err = svc.Preview(fr, s)
	require.NoError(t, err)
	want, err := schedule.Describe(s, i18n.French)
	require.NoError(t, err)
	assert.Equal(t, want, got.Sentence)
	wantNote, err := schedule.Note(s, i18n.French)
	require.NoError(t, err)
	assert.Equal(t, wantNote, got.Note)
}

func TestSchedulePreviewNoDate(t *testing.T) {
	got, err := service.NewScheduleService(fixedClock).Preview(t.Context(),
		schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}})
	require.NoError(t, err)
	assert.Equal(t, "Once, whenever it gets done.", got.Sentence)
	assert.Equal(t, "No date. It waits on the list.", got.Note)
	assert.Empty(t, got.NextDates)
}

func TestSchedulePreviewOneOffHasNoNote(t *testing.T) {
	got, err := service.NewScheduleService(fixedClock).Preview(t.Context(),
		schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.Deadline, Date: date(t, "2026-12-12")}})
	require.NoError(t, err)
	assert.Equal(t, "Once, by Saturday 12 December 2026.", got.Sentence)
	assert.Empty(t, got.Note)
	assert.Equal(t, []schedule.Date{date(t, "2026-12-12")}, got.NextDates)
}

func TestSchedulePreviewRefusals(t *testing.T) {
	svc := service.NewScheduleService(fixedClock)
	tests := []struct {
		name   string
		s      schedule.Schedule
		field  string
		reason schedule.Reason
	}{
		{"a date before today", schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: date(t, "2026-12-04")}},
			"oneOff.date", schedule.OneOffDatePast},
		{"no weekday", schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{Pattern: schedule.ChosenWeekdays, Every: 1, From: date(t, "2026-12-01")}},
			"calendar.weekdays", schedule.WeekdaysEmpty},
		{"no kind", schedule.Schedule{}, "kind", schedule.KindUnknown},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := svc.Preview(t.Context(), tt.s)
			var ve *schedule.ValidationError
			require.ErrorAs(t, err, &ve)
			assert.Equal(t, tt.field, ve.Field)
			assert.Equal(t, tt.reason, ve.Reason)
		})
	}
}

// The preview's decision is logged at Debug with ids only: the kind, the
// pattern, how many dates and the language, never the sentence.
func TestSchedulePreviewIsLoggedAtDebug(t *testing.T) {
	ctx, rec := logtest.Context(t, i18n.WithLanguage(t.Context(), i18n.French))
	s := schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
		Pattern: schedule.ChosenWeekdays, Every: 1, Weekdays: []time.Weekday{time.Monday}, From: date(t, "2026-11-30"),
	}}
	got, err := service.NewScheduleService(fixedClock).Preview(ctx, s)
	require.NoError(t, err)

	line := rec.One("schedule previewed")
	assert.Equal(t, "DEBUG", line.Level)
	assert.Equal(t, schedule.CalendarKind.String(), line.Str("kind"))
	assert.Equal(t, schedule.ChosenWeekdays.String(), line.Str("pattern"))
	assert.Equal(t, i18n.French.String(), line.Str("language"))
	assert.InDelta(t, 3, line.Attrs[observability.KeyCount], 0)
	assert.NotContains(t, rec.Text(), got.Sentence)
}
