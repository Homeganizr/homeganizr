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
	} {
		loc, err := time.LoadLocation(c.zone)
		require.NoError(t, err)
		got := dayStart(c.day, loc)
		assert.True(t, c.want.Equal(got), "%s %s: got %s, want %s", c.zone, c.day, got.UTC(), c.want)
		assert.Equal(t, c.day, dateIn(got, loc), "%s %s is on its day", c.zone, c.day)
		assert.Equal(t, c.day.AddDays(-1), dateIn(got.Add(-time.Nanosecond), loc), "%s %s: the moment before is the day before", c.zone, c.day)
	}
}
