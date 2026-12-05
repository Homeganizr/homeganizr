package schedule

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// TestDateMatchesTimePackage cross-checks the civil arithmetic against the
// standard library over a wide range of days.
func TestDateMatchesTimePackage(t *testing.T) {
	start := time.Date(1, time.January, 1, 0, 0, 0, 0, time.UTC)
	end := time.Date(9999, time.December, 31, 0, 0, 0, 0, time.UTC)
	base := Date{Year: 1, Month: time.January, Day: 1}
	for tm, n := start, 0; !tm.After(end); tm, n = tm.AddDate(0, 0, 97), n+97 {
		want := Date{Year: tm.Year(), Month: tm.Month(), Day: tm.Day()}
		got := base.AddDays(n)
		require.Equal(t, want, got, "day %d", n)
		require.Equal(t, tm.Weekday(), got.Weekday(), "weekday of %s", got)
		require.Equal(t, n, base.DaysUntil(got))
		require.True(t, got.Valid())
	}
}

func TestDateAddMonths(t *testing.T) {
	tests := []struct {
		from string
		n    int
		want string
	}{
		{"2027-01-31", 1, "2027-02-28"},
		{"2028-01-31", 1, "2028-02-29"},
		{"2027-01-31", 2, "2027-03-31"},
		{"2027-01-31", 3, "2027-04-30"},
		{"2027-03-31", -1, "2027-02-28"},
		{"2026-12-15", 1, "2027-01-15"},
		{"2027-01-15", -1, "2026-12-15"},
		{"2024-02-29", 12, "2025-02-28"},
		{"2024-02-29", 48, "2028-02-29"},
		{"2024-02-29", 1200, "2124-02-29"},
		{"2100-02-28", 0, "2100-02-28"},
	}
	for _, tt := range tests {
		assert.Equal(t, day(tt.want), day(tt.from).AddMonths(tt.n), "%s %+d months", tt.from, tt.n)
	}
	assert.False(t, day("9999-12-31").AddMonths(1).Valid())
	assert.False(t, day("0001-01-01").AddDays(-1).Valid())
}

func TestDaysInAndLeapYears(t *testing.T) {
	assert.Equal(t, 29, DaysIn(2000, time.February))
	assert.Equal(t, 28, DaysIn(2100, time.February))
	assert.Equal(t, 29, DaysIn(2028, time.February))
	assert.Equal(t, 28, DaysIn(2027, time.February))
	assert.Equal(t, 30, DaysIn(2027, time.April))
	assert.Equal(t, 31, DaysIn(2027, time.December))
}

func TestParseDate(t *testing.T) {
	d, err := ParseDate("2027-03-14")
	require.NoError(t, err)
	assert.Equal(t, Date{Year: 2027, Month: time.March, Day: 14}, d)
	assert.Equal(t, "2027-03-14", d.String())

	for _, bad := range []string{"", "2027-3-14", "2027-02-29", "2027-13-01", "0000-01-01", "2027/03/14", "2027-03-1x", "+027-03-14"} {
		_, err := ParseDate(bad)
		assert.ErrorIs(t, err, ErrInvalidDate, bad)
	}
	_, err = NewDate(2027, time.February, 29)
	require.ErrorIs(t, err, ErrInvalidDate)
}

func TestDateTextRoundTrip(t *testing.T) {
	var d Date
	require.NoError(t, d.UnmarshalText([]byte("2028-02-29")))
	b, err := d.MarshalText()
	require.NoError(t, err)
	assert.Equal(t, "2028-02-29", string(b))

	require.NoError(t, d.UnmarshalText(nil))
	assert.True(t, d.IsZero())
	assert.Empty(t, d.String())
	assert.Error(t, d.UnmarshalText([]byte("nope")))
}

func TestDateCompare(t *testing.T) {
	a, b := day("2026-12-31"), day("2027-01-01")
	assert.Equal(t, -1, a.Compare(b))
	assert.Equal(t, 1, b.Compare(a))
	assert.Equal(t, 0, a.Compare(a))
	assert.True(t, a.Before(b))
	assert.True(t, b.After(a))
	assert.Equal(t, 1, a.DaysUntil(b))
}
