package service

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
)

// A day starts at its first moment: midnight, or where the clocks jump to on
// a day whose midnight never happens. Go's time.Date puts a missing midnight
// on the day before, which would make that day turn twice.
func TestADayStartsAtItsFirstMoment(t *testing.T) {
	for _, c := range []struct {
		zone string
		day  schedule.Date
		want time.Time
	}{
		{"Europe/Paris", schedule.Date{Year: 2026, Month: time.March, Day: 29}, time.Date(2026, 3, 28, 23, 0, 0, 0, time.UTC)},   // the clocks jump at 02:00
		{"Europe/Paris", schedule.Date{Year: 2026, Month: time.October, Day: 26}, time.Date(2026, 10, 25, 23, 0, 0, 0, time.UTC)}, // the day after the hour back
		{"America/New_York", schedule.Date{Year: 2026, Month: time.March, Day: 8}, time.Date(2026, 3, 8, 5, 0, 0, 0, time.UTC)},
		{"America/New_York", schedule.Date{Year: 2026, Month: time.November, Day: 1}, time.Date(2026, 11, 1, 4, 0, 0, 0, time.UTC)},
		{"America/Havana", schedule.Date{Year: 2026, Month: time.March, Day: 8}, time.Date(2026, 3, 8, 5, 0, 0, 0, time.UTC)},     // midnight is skipped: 01:00 CDT
		{"America/Havana", schedule.Date{Year: 2026, Month: time.November, Day: 1}, time.Date(2026, 11, 1, 4, 0, 0, 0, time.UTC)}, // midnight twice: the first
		{"Africa/Cairo", schedule.Date{Year: 2026, Month: time.April, Day: 24}, time.Date(2026, 4, 23, 22, 0, 0, 0, time.UTC)},    // midnight is skipped: 01:00 EEST
		{"America/Santiago", schedule.Date{Year: 2026, Month: time.September, Day: 6}, time.Date(2026, 9, 6, 4, 0, 0, 0, time.UTC)},
		{"Pacific/Kiritimati", schedule.Date{Year: 2026, Month: time.December, Day: 6}, time.Date(2026, 12, 5, 10, 0, 0, 0, time.UTC)},
		{"Pacific/Pago_Pago", schedule.Date{Year: 2026, Month: time.December, Day: 6}, time.Date(2026, 12, 6, 11, 0, 0, 0, time.UTC)},
		{"Asia/Kathmandu", schedule.Date{Year: 2026, Month: time.December, Day: 6}, time.Date(2026, 12, 5, 18, 15, 0, 0, time.UTC)},
		{"Asia/Amman", schedule.Date{Year: 2021, Month: time.October, Day: 29}, time.Date(2021, 10, 28, 21, 0, 0, 0, time.UTC)}, // back from 01:00 to 00:00: midnight twice
		{"Asia/Amman", schedule.Date{Year: 2021, Month: time.February, Day: 26}, time.Date(2021, 2, 25, 22, 0, 0, 0, time.UTC)}, // midnight is skipped: 01:00 EEST
		{"America/Asuncion", schedule.Date{Year: 2021, Month: time.October, Day: 3}, time.Date(2021, 10, 3, 4, 0, 0, 0, time.UTC)}, // midnight is skipped
	} {
		loc, err := time.LoadLocation(c.zone)
		require.NoError(t, err)
		got := dayStart(c.day, loc)
		assert.True(t, c.want.Equal(got), "%s %s: got %s, want %s", c.zone, c.day, got.UTC(), c.want)
		assert.Equal(t, c.day, dateIn(got, loc), "%s %s is on its day", c.zone, c.day)
		assert.Equal(t, c.day.AddDays(-1), dateIn(got.Add(-time.Nanosecond), loc), "%s %s: the moment before is the day before", c.zone, c.day)
	}
}

// Every day in zones whose clocks move at or around midnight, from 1995 to
// 2030, starts at the first moment on it, and the same answer comes every
// time it is asked.
func TestEveryDayStartsAtItsFirstMomentInAwkwardZones(t *testing.T) {
	zones := []string{
		"Asia/Amman", "Asia/Gaza", "Africa/Cairo", "America/Havana", "America/Santiago",
		"Australia/Lord_Howe", "Pacific/Chatham", "Asia/Kathmandu", "Asia/Tehran", "Asia/Beirut",
		"Asia/Damascus", "America/Asuncion", "Europe/Paris", "America/New_York", "Pacific/Apia",
		"America/Sao_Paulo", "Atlantic/Azores", "America/Godthab",
	}
	for _, zone := range zones {
		loc, err := time.LoadLocation(zone)
		require.NoError(t, err)
		d := schedule.Date{Year: 1995, Month: time.January, Day: 1}
		end := schedule.Date{Year: 2031, Month: time.January, Day: 1}
		for ; d.Before(end); d = d.AddDays(1) {
			got := dayStart(d, loc)
			if dateIn(got, loc) == d.AddDays(1) && dateIn(got.Add(-time.Nanosecond), loc) == d.AddDays(-1) {
				// A day the zone skipped whole starts with the next one.
				assert.True(t, got.Equal(dayStart(d.AddDays(1), loc)), "%s %s", zone, d)
				continue
			}
			if dateIn(got, loc) != d {
				t.Fatalf("%s %s: %s is on %s", zone, d, got.UTC(), dateIn(got, loc))
			}
			if !got.Equal(dayStart(d, loc)) {
				t.Fatalf("%s %s: two answers", zone, d)
			}
			for q := 1; q <= 120; q++ { // no earlier moment on d, to the quarter hour
				if before := got.Add(-time.Duration(q) * 15 * time.Minute); dateIn(before, loc) == d {
					t.Fatalf("%s %s: %s is earlier and on the day, %s is not first", zone, d, before.UTC(), got.UTC())
				}
			}
		}
	}
}
