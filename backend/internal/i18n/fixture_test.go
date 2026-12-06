package i18n_test

import (
	"os"
	"testing"
	"testing/fstest"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
)

// TestCataloguesCanExpressFrenchAndSpanish renders schedule sentences with
// throwaway French and Spanish catalogues (testdata/fixture) to prove the
// structure lets a translator get word order, agreement, ordinals, lists and
// dates right without any language-specific Go code.
func TestCataloguesCanExpressFrenchAndSpanish(t *testing.T) {
	i18n.UseCatalogues(t, os.DirFS("testdata/fixture"), "fr.toml", "es.toml")

	date := func(s string) schedule.Date {
		d, err := schedule.ParseDate(s)
		require.NoError(t, err)
		return d
	}
	weekday := func(w time.Weekday) *time.Weekday { return &w }
	calendar := func(c schedule.Calendar) schedule.Schedule {
		c.From = date("2026-03-01")
		return schedule.Schedule{Kind: schedule.CalendarKind, Calendar: c}
	}
	firstWednesday := calendar(schedule.Calendar{Pattern: schedule.NthWeekday, Every: 3, Ordinal: 1, Weekday: weekday(time.Wednesday)})
	firstWednesdayMonthly := calendar(schedule.Calendar{Pattern: schedule.NthWeekday, Every: 1, Ordinal: 1, Weekday: weekday(time.Wednesday)})
	mondayThursday := calendar(schedule.Calendar{Pattern: schedule.ChosenWeekdays, Every: 1, Weekdays: []time.Weekday{time.Thursday, time.Monday}})
	threeDays := calendar(schedule.Calendar{Pattern: schedule.ChosenWeekdays, Every: 2, Weekdays: []time.Weekday{time.Thursday, time.Monday, time.Wednesday}})
	saturdays := calendar(schedule.Calendar{Pattern: schedule.ChosenWeekdays, Every: 1, Weekdays: []time.Weekday{time.Saturday}})
	everyOtherSaturday := calendar(schedule.Calendar{Pattern: schedule.ChosenWeekdays, Every: 2, Weekdays: []time.Weekday{time.Saturday}})
	first := calendar(schedule.Calendar{Pattern: schedule.DayOfMonth, Every: 1, DayOfMonth: 1})
	fifteenth := calendar(schedule.Calendar{Pattern: schedule.DayOfMonth, Every: 1, DayOfMonth: 15})
	fifteenthBimonthly := calendar(schedule.Calendar{Pattern: schedule.DayOfMonth, Every: 2, DayOfMonth: 15})
	last := calendar(schedule.Calendar{Pattern: schedule.DayOfMonth, Every: 2, DayOfMonth: 31})
	monthlyAfterDone := schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
		Interval: schedule.Interval{Every: 1, Unit: schedule.Months}, FirstDue: date("2026-03-01"),
	}}
	once := schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: date("2026-03-01")}}

	tests := []struct {
		s    schedule.Schedule
		fr   string
		es   string
		desc string
	}{
		{firstWednesday, "Le premier mercredi du mois, tous les 3 mois.", "El primer miércoles del mes, cada 3 meses.", "ordinal, plural"},
		{firstWednesdayMonthly, "Le premier mercredi de chaque mois.", "El primer miércoles de cada mes.", "interval of 1 worded as a whole"},
		{mondayThursday, "Tous les lundis et jeudis.", "Todos los lunes y jueves.", "plural weekdays, list of two"},
		{threeDays, "Le lundi, le mercredi et le jeudi, toutes les 2 semaines.", "Los lunes, miércoles y jueves, cada 2 semanas.", "recurring weekdays, list of three"},
		{saturdays, "Tous les samedis.", "Todos los sábados.", "one weekday, every week"},
		{everyOtherSaturday, "Le samedi, toutes les 2 semaines.", "Los sábados, cada 2 semanas.", "one weekday, every 2 weeks"},
		{first, "Le 1er de chaque mois.", "El día 1 de cada mes.", "French 1er"},
		// The Spanish fixture has no day ordinals: its message does not show
		// one, so the sentence stays Spanish.
		{fifteenth, "Le 15 de chaque mois.", "El día 15 de cada mes.", "day of month, every month"},
		{fifteenthBimonthly, "Le 15 du mois, tous les 2 mois.", "El día 15 del mes, cada 2 meses.", "day of month, every 2 months"},
		{monthlyAfterDone, "Chaque mois, à compter de la dernière fois.", "Cada mes, contando desde la última vez.", "after completion"},
		// The fixture has no French for "In shorter months": the whole text
		// falls back to English, not that sentence alone.
		{last, "The 31st of the month, every 2 months. In shorter months, the last day.", "", "a missing second sentence makes the whole text English"},
		{once, "Une fois, le dimanche 1er mars 2026.", "", "long date with 1er"},
	}
	for _, tt := range tests {
		t.Run(tt.desc, func(t *testing.T) {
			got, err := schedule.Describe(tt.s, i18n.French)
			require.NoError(t, err)
			assert.Equal(t, tt.fr, got)
			if tt.es != "" {
				got, err = schedule.Describe(tt.s, i18n.Spanish)
				require.NoError(t, err)
				assert.Equal(t, tt.es, got)
			}
		})
	}

	assert.Equal(t, "samedi 12 décembre 2026", schedule.LongDate(date("2026-12-12"), i18n.French))
	assert.Equal(t, "dimanche 1er mars 2026", schedule.LongDate(date("2026-03-01"), i18n.French))
	assert.Equal(t, "sábado 12 de diciembre de 2026", schedule.LongDate(date("2026-12-12"), i18n.Spanish))

	// A validation message follows the language too.
	err := schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
		Pattern: schedule.ChosenWeekdays, Every: 1, From: date("2026-03-01"),
	}}.Validate()
	var ve *schedule.ValidationError
	require.ErrorAs(t, err, &ve)
	assert.Equal(t, "Choisis au moins un jour.", ve.Message(i18n.French))
	assert.Equal(t, "Pick at least one weekday.", ve.Message(i18n.Spanish), "no Spanish in the fixture: English")
}

// TestFallbackIsWholeSentence: when a sentence, or any piece it shows (a
// weekday, a month, a day, the list's words), is missing in the language,
// the whole sentence is in English, never English words around French or
// Spanish pieces ("Lundi et jeudi, every week.").
func TestFallbackIsWholeSentence(t *testing.T) {
	i18n.UseCatalogues(t, os.DirFS("testdata/fixture"), "fr.toml", "es.toml")

	date := func(s string) schedule.Date {
		d, err := schedule.ParseDate(s)
		require.NoError(t, err)
		return d
	}
	tuesdayThursday := schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
		Pattern: schedule.ChosenWeekdays, Every: 2, Weekdays: []time.Weekday{time.Thursday, time.Tuesday}, From: date("2026-03-01"),
	}}
	onceOnSaturday := schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: date("2026-12-12")}}

	tests := []struct {
		desc string
		s    schedule.Schedule
		lang language.Tag
		want string
	}{
		{"the sentence is missing, its date is not", onceOnSaturday, i18n.Spanish, "Once, on Saturday 12 December 2026."},
		{"the sentence is there, one weekday is missing", tuesdayThursday, i18n.French, "Tuesday and Thursday, every 2 weeks."},
	}
	for _, tt := range tests {
		t.Run(tt.desc, func(t *testing.T) {
			got, err := schedule.Describe(tt.s, tt.lang)
			require.NoError(t, err)
			assert.Equal(t, tt.want, got)
			english, err := schedule.Describe(tt.s, i18n.English)
			require.NoError(t, err)
			assert.Equal(t, english, got)
		})
	}

	// The editor's note is one text too: with "Counted from" in French and
	// "Fixed to the calendar" missing, both sentences are English.
	files := fstest.MapFS{"fr.toml": {Data: append(frFixture(t), []byte("\n[schedule.note.counted_from]\nother = \"À partir du {{.Date}}.\"\n")...)}}
	i18n.UseCatalogues(t, files, "fr.toml")
	dayOfMonth := schedule.Schedule{Kind: schedule.CalendarKind, Calendar: schedule.Calendar{
		Pattern: schedule.DayOfMonth, Every: 1, DayOfMonth: 15, From: date("2026-03-01"),
	}}
	partial, err := schedule.Note(dayOfMonth, i18n.French)
	require.NoError(t, err)
	englishPartial, err := schedule.Note(dayOfMonth, i18n.English)
	require.NoError(t, err)
	assert.Equal(t, englishPartial, partial)
	assert.NotContains(t, partial, "À partir")
	i18n.UseCatalogues(t, os.DirFS("testdata/fixture"), "fr.toml", "es.toml")

	// A date alone: no Spanish for March in the fixture.
	assert.Equal(t, "Sunday 1 March 2026", schedule.LongDate(date("2026-03-01"), i18n.Spanish))

	// The editor's note: no French for it in the fixture, its date is in
	// English too.
	monthly := schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
		Interval: schedule.Interval{Every: 1, Unit: schedule.Months}, FirstDue: date("2026-03-01"),
	}}
	note, err := schedule.Note(monthly, i18n.French)
	require.NoError(t, err)
	englishNote, err := schedule.Note(monthly, i18n.English)
	require.NoError(t, err)
	assert.Equal(t, englishNote, note)
	assert.Contains(t, note, "Sunday 1 March 2026")

	// A refusal that names a date.
	ve := &schedule.ValidationError{Field: "calendar.end", Reason: schedule.EndBeforeStart, Start: date("2026-03-01")}
	assert.Equal(t, ve.Message(i18n.English), ve.Message(i18n.French))
	assert.Contains(t, ve.Message(i18n.French), "Sunday 1 March 2026")
}

func frFixture(t *testing.T) []byte {
	t.Helper()
	buf, err := os.ReadFile("testdata/fixture/fr.toml")
	require.NoError(t, err)
	return buf
}
