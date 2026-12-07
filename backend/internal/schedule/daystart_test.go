package service

import (
	"archive/zip"
	"fmt"
	"io"
	"os/exec"
	"path/filepath"
	"strings"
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

// awkwardZones are zones whose clocks move at or around midnight, or by
// odd amounts, and two ordinary ones.
var awkwardZones = []string{
	"Asia/Amman", "Asia/Gaza", "Africa/Cairo", "America/Havana", "America/Santiago",
	"Australia/Lord_Howe", "Pacific/Chatham", "Asia/Kathmandu", "Asia/Tehran", "Asia/Beirut",
	"Asia/Damascus", "America/Asuncion", "Europe/Paris", "America/New_York", "Pacific/Apia",
	"America/Sao_Paulo", "Atlantic/Azores", "America/Godthab",
}

// Every day from 1995 to 2100 starts at the first moment on it, and the same
// answer comes every time it is asked: with the host's time zone data, and
// with the copy Go embeds (time/tzdata, the binary's fallback), whose
// transitions after 2037 or so Go computes from each zone's rule. There,
// Go's zone periods end at the turn of some years at the very instant asked
// about; dayStart must still end, and quickly.
func TestEveryDayStartsAtItsFirstMomentInAwkwardZones(t *testing.T) {
	embedded := embeddedZones(t)
	for _, source := range []struct {
		name string
		load func(string) (*time.Location, error)
	}{{"host", time.LoadLocation}, {"embedded", embedded}} {
		for _, zone := range awkwardZones {
			loc, err := source.load(zone)
			require.NoError(t, err, "%s %s", source.name, zone)
			done := make(chan string, 1)
			go func() { done <- everyDayStartsAtItsFirstMoment(loc, 1995, 2100) }()
			select {
			case problem := <-done:
				if problem != "" {
					t.Fatalf("%s data, %s %s", source.name, zone, problem)
				}
			case <-time.After(30 * time.Second):
				t.Fatalf("%s data, %s: dayStart did not end", source.name, zone)
			}
		}
	}
}

// everyDayStartsAtItsFirstMoment checks every day of the years in loc and
// returns the first problem, or "".
func everyDayStartsAtItsFirstMoment(loc *time.Location, from, to int) string {
	end := schedule.Date{Year: to + 1, Month: time.January, Day: 1}
	for d := (schedule.Date{Year: from, Month: time.January, Day: 1}); d.Before(end); d = d.AddDays(1) {
		got := dayStart(d, loc)
		if dateIn(got, loc) == d.AddDays(1) && dateIn(got.Add(-time.Nanosecond), loc) == d.AddDays(-1) {
			// A day the zone skipped whole starts with the next one.
			if !got.Equal(dayStart(d.AddDays(1), loc)) {
				return fmt.Sprintf("%s: a skipped day does not start with the next", d)
			}
			continue
		}
		if dateIn(got, loc) != d {
			return fmt.Sprintf("%s: %s is on %s", d, got.UTC(), dateIn(got, loc))
		}
		if !got.Equal(dayStart(d, loc)) {
			return fmt.Sprintf("%s: two answers", d)
		}
		if dateIn(got.Add(-time.Nanosecond), loc) == d {
			return fmt.Sprintf("%s: the moment before %s is on the day too", d, got.UTC())
		}
		if !clocksMovedBefore(got.In(loc)) {
			continue // the moment before is on an earlier day, and the clock ran evenly
		}
		for q := 1; q <= 120; q++ { // no earlier moment on d, to the quarter hour
			if before := got.Add(-time.Duration(q) * 15 * time.Minute); dateIn(before, loc) == d {
				return fmt.Sprintf("%s: %s is earlier and on the day, %s is not first", d, before.UTC(), got.UTC())
			}
		}
	}
	return ""
}

// clocksMovedBefore reports whether the offset changed in the 30 hours
// before t, in t's location (seen at a few instants).
func clocksMovedBefore(t time.Time) bool {
	_, now := t.Zone()
	for _, back := range []time.Duration{5, 10, 15, 20, 25, 30} {
		if _, then := t.Add(-back * time.Hour).Zone(); then != now {
			return true
		}
	}
	return false
}

// embeddedZones loads zones from the copy of the time zone data Go embeds in
// a binary that imports time/tzdata (the same zip as GOROOT's).
func embeddedZones(t *testing.T) func(string) (*time.Location, error) {
	t.Helper()
	out, err := exec.CommandContext(t.Context(), "go", "env", "GOROOT").Output()
	require.NoError(t, err)
	zr, err := zip.OpenReader(filepath.Join(strings.TrimSpace(string(out)), "lib", "time", "zoneinfo.zip"))
	require.NoError(t, err)
	t.Cleanup(func() { _ = zr.Close() })
	return func(name string) (*time.Location, error) {
		f, err := zr.Open(name)
		if err != nil {
			return nil, err
		}
		defer func() { _ = f.Close() }()
		data, err := io.ReadAll(f)
		if err != nil {
			return nil, err
		}
		return time.LoadLocationFromTZData(name, data)
	}
}

// Around the turn of the years where Go's zone periods misbehave, with the
// embedded data, each day still starts at its midnight.
func TestADayStartsAtMidnightAroundTheTurnOfTheYear(t *testing.T) {
	loc, err := embeddedZones(t)("Europe/Paris")
	require.NoError(t, err)
	for _, c := range []struct {
		day  schedule.Date
		want time.Time
	}{
		{schedule.Date{Year: 2028, Month: time.December, Day: 30}, time.Date(2028, 12, 29, 23, 0, 0, 0, time.UTC)},
		{schedule.Date{Year: 2028, Month: time.December, Day: 31}, time.Date(2028, 12, 30, 23, 0, 0, 0, time.UTC)},
		{schedule.Date{Year: 2029, Month: time.January, Day: 1}, time.Date(2028, 12, 31, 23, 0, 0, 0, time.UTC)},
		{schedule.Date{Year: 2029, Month: time.January, Day: 2}, time.Date(2029, 1, 1, 23, 0, 0, 0, time.UTC)},
		{schedule.Date{Year: 2041, Month: time.January, Day: 1}, time.Date(2040, 12, 31, 23, 0, 0, 0, time.UTC)},
	} {
		got := make(chan time.Time, 1)
		go func() { got <- dayStart(c.day, loc) }()
		select {
		case g := <-got:
			assert.True(t, c.want.Equal(g), "%s: got %s, want %s", c.day, g.UTC(), c.want)
		case <-time.After(5 * time.Second):
			t.Fatalf("%s: dayStart did not end", c.day)
		}
	}
}
