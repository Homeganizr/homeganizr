package schedule

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func mustTime(t *testing.T, s string) TimeOfDay {
	t.Helper()
	at, err := ParseTimeOfDay(s)
	require.NoError(t, err)
	return at
}

func TestParseTimeOfDay(t *testing.T) {
	for _, s := range []string{"00:00", "08:05", "12:00", "23:59"} {
		at, err := ParseTimeOfDay(s)
		require.NoError(t, err, s)
		assert.Equal(t, s, at.String())
		assert.False(t, at.IsZero(), "%s is a time, midnight too", s)
	}
	at := mustTime(t, "17:45")
	assert.Equal(t, 17, at.Hour())
	assert.Equal(t, 45, at.Minute())
	for _, s := range []string{"", "8:00", "08:00:00", "24:00", "23:60", "0800", "08-00", "08:0a", " 08:00", "8:00 AM", "-1:00", "０８:００"} {
		_, err := ParseTimeOfDay(s)
		assert.ErrorIs(t, err, ErrInvalidTimeOfDay, "%q", s)
	}
	assert.Empty(t, TimeOfDay{}.String(), "no time")
}

func TestTimeOfDayCompare(t *testing.T) {
	early, late := mustTime(t, "00:00"), mustTime(t, "23:59")
	assert.Equal(t, -1, early.Compare(late))
	assert.Equal(t, 1, late.Compare(early))
	assert.Equal(t, 0, late.Compare(mustTime(t, "23:59")))
	assert.Equal(t, 1, TimeOfDay{}.Compare(late), "no time comes after every time")
	assert.Equal(t, -1, late.Compare(TimeOfDay{}))
	assert.Equal(t, 0, TimeOfDay{}.Compare(TimeOfDay{}))
}

// zoneSources loads a zone from the host's time zone data and from the copy
// Go embeds: the binary falls back to the second.
func zoneSources(t *testing.T) map[string]func(string) (*time.Location, error) {
	t.Helper()
	return map[string]func(string) (*time.Location, error){
		"host":     time.LoadLocation,
		"embedded": embeddedZones(t),
	}
}

// A task's due moment is its time on its day; on the day the clocks jump
// over that time, the moment they jump; on the day they go back over it,
// its first pass; without a time, the start of the next day. Northern and
// southern zones, and Lord Howe, whose clocks move by half an hour.
func TestDueMoment(t *testing.T) {
	for _, c := range []struct {
		name string
		zone string
		day  Date
		at   string // "" for no time
		want time.Time
	}{
		{"an ordinary day", "Europe/Paris", Date{2026, time.December, 7}, "08:00", time.Date(2026, 12, 7, 7, 0, 0, 0, time.UTC)},
		{"midnight", "Europe/Paris", Date{2026, time.December, 7}, "00:00", time.Date(2026, 12, 6, 23, 0, 0, 0, time.UTC)},
		{"no time: the end of the day", "Europe/Paris", Date{2026, time.December, 7}, "", time.Date(2026, 12, 7, 23, 0, 0, 0, time.UTC)},

		// Paris: forward 02:00 -> 03:00 on 29 March, back 03:00 -> 02:00 on 25 October.
		{"north, skipped", "Europe/Paris", Date{2026, time.March, 29}, "02:30", time.Date(2026, 3, 29, 1, 0, 0, 0, time.UTC)},
		{"north, just before the jump", "Europe/Paris", Date{2026, time.March, 29}, "01:59", time.Date(2026, 3, 29, 0, 59, 0, 0, time.UTC)},
		{"north, where it jumps to", "Europe/Paris", Date{2026, time.March, 29}, "03:00", time.Date(2026, 3, 29, 1, 0, 0, 0, time.UTC)},
		{"north, twice: the first pass", "Europe/Paris", Date{2026, time.October, 25}, "02:30", time.Date(2026, 10, 25, 0, 30, 0, 0, time.UTC)},
		{"north, no time on a short day", "Europe/Paris", Date{2026, time.March, 29}, "", time.Date(2026, 3, 29, 22, 0, 0, 0, time.UTC)},
		{"north, no time on a long day", "Europe/Paris", Date{2026, time.October, 25}, "", time.Date(2026, 10, 25, 23, 0, 0, 0, time.UTC)},

		// Sydney: forward 02:00 -> 03:00 on 4 October, back 03:00 -> 02:00 on 5 April.
		{"south, skipped", "Australia/Sydney", Date{2026, time.October, 4}, "02:30", time.Date(2026, 10, 3, 16, 0, 0, 0, time.UTC)},
		{"south, twice: the first pass", "Australia/Sydney", Date{2026, time.April, 5}, "02:30", time.Date(2026, 4, 4, 15, 30, 0, 0, time.UTC)},
		{"south, after the second pass", "Australia/Sydney", Date{2026, time.April, 5}, "03:00", time.Date(2026, 4, 4, 17, 0, 0, 0, time.UTC)},

		// Lord Howe: forward 02:00 -> 02:30 on 4 October, back 02:00 -> 01:30 on 5 April.
		{"half an hour, skipped", "Australia/Lord_Howe", Date{2026, time.October, 4}, "02:15", time.Date(2026, 10, 3, 15, 30, 0, 0, time.UTC)},
		{"half an hour, where it jumps to", "Australia/Lord_Howe", Date{2026, time.October, 4}, "02:30", time.Date(2026, 10, 3, 15, 30, 0, 0, time.UTC)},
		{"half an hour, twice: the first pass", "Australia/Lord_Howe", Date{2026, time.April, 5}, "01:45", time.Date(2026, 4, 4, 14, 45, 0, 0, time.UTC)},
		{"half an hour, no time", "Australia/Lord_Howe", Date{2026, time.April, 5}, "", time.Date(2026, 4, 5, 13, 30, 0, 0, time.UTC)},

		// Havana's clocks move at midnight: the end of the day before the
		// jump is where it jumps; the day the clocks go back ends once.
		{"midnight skipped: the end of the day before", "America/Havana", Date{2026, time.March, 7}, "", time.Date(2026, 3, 8, 5, 0, 0, 0, time.UTC)},
		{"midnight twice: the end of the day before", "America/Havana", Date{2026, time.October, 31}, "", time.Date(2026, 11, 1, 4, 0, 0, 0, time.UTC)},
		{"midnight twice: its first pass", "America/Havana", Date{2026, time.November, 1}, "00:30", time.Date(2026, 11, 1, 4, 30, 0, 0, time.UTC)},
	} {
		for source, load := range zoneSources(t) {
			loc, err := load(c.zone)
			require.NoError(t, err)
			var at TimeOfDay
			if c.at != "" {
				at = mustTime(t, c.at)
			}
			got := DueMoment(c.day, at, loc)
			assert.True(t, c.want.Equal(got), "%s (%s, %s data): got %s, want %s", c.name, c.zone, source, got.UTC(), c.want)
		}
	}
}

func TestDueMomentAtLeapYearTurnWithEmbeddedZones(t *testing.T) {
	loc, err := embeddedZones(t)("Europe/Paris")
	require.NoError(t, err)
	for day := (Date{2028, time.December, 30}); day != (Date{2029, time.January, 3}); day = day.AddDays(1) {
		for _, at := range []string{"00:00", "08:30", "23:59"} {
			clock := mustTime(t, at)
			want := time.Date(day.Year, day.Month, day.Day, clock.Hour()-1, clock.Minute(), 0, 0, time.UTC)
			got := DueMoment(day, clock, loc)
			assert.True(t, want.Equal(got), "%s %s: got %s, want %s", day, at, got.UTC(), want)
		}
	}
}

// Within one day, due moments never go back as the time goes on, and every
// time is due before the day ends: the order by moment and the order by the
// time as given agree, ties apart. Every minute of the days the clocks
// change, in the zones above.
func TestDueMomentsFollowTheTimesOfADay(t *testing.T) {
	days := map[string][]Date{
		"Europe/Paris":        {{2026, time.March, 29}, {2026, time.October, 25}},
		"Australia/Sydney":    {{2026, time.October, 4}, {2026, time.April, 5}},
		"Australia/Lord_Howe": {{2026, time.October, 4}, {2026, time.April, 5}},
		"America/Havana":      {{2026, time.March, 8}, {2026, time.November, 1}},
	}
	for zone, ds := range days {
		loc, err := time.LoadLocation(zone)
		require.NoError(t, err)
		for _, d := range ds {
			end := DueMoment(d, TimeOfDay{}, loc)
			assert.True(t, end.Equal(DayStart(d.AddDays(1), loc)), "%s %s: no time is the start of the next day", zone, d)
			var previous time.Time
			for m := range minutesPerDay {
				at, err := NewTimeOfDay(m/60, m%60)
				require.NoError(t, err)
				got := DueMoment(d, at, loc)
				if !previous.IsZero() {
					assert.False(t, got.Before(previous), "%s %s %s goes back", zone, d, at)
				}
				assert.False(t, got.After(end), "%s %s %s is after the day ends", zone, d, at)
				assert.False(t, got.Before(DayStart(d, loc)), "%s %s %s is before the day starts", zone, d, at)
				previous = got
			}
		}
	}
}
