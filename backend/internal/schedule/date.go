package schedule

import (
	"errors"
	"fmt"
	"time"
)

// ErrInvalidDate reports a date that does not exist or lies outside the
// supported range (years 1 to 9999).
var ErrInvalidDate = errors.New("invalid date")

const (
	minYear = 1
	maxYear = 9999
)

// Date is a whole calendar day with no time of day and no time zone. The
// caller converts "now in the household's zone" to a Date before calling
// the engine. The zero Date means "no date".
//
// Only the time.Month and time.Weekday enums are borrowed from the time
// package; no time.Time is ever involved, so zones cannot leak in.
type Date struct {
	Year  int
	Month time.Month
	Day   int
}

// NewDate returns the date, or ErrInvalidDate if it does not exist or the
// year is outside 1..9999.
func NewDate(year int, month time.Month, day int) (Date, error) {
	d := Date{Year: year, Month: month, Day: day}
	if !d.Valid() {
		return Date{}, fmt.Errorf("%w: %04d-%02d-%02d", ErrInvalidDate, year, int(month), day)
	}
	return d, nil
}

// ParseDate parses an ISO 8601 calendar date, "YYYY-MM-DD".
func ParseDate(s string) (Date, error) {
	if len(s) != 10 || s[4] != '-' || s[7] != '-' {
		return Date{}, fmt.Errorf("%w: %q is not YYYY-MM-DD", ErrInvalidDate, s)
	}
	num := func(part string) (int, bool) {
		n := 0
		for _, c := range part {
			if c < '0' || c > '9' {
				return 0, false
			}
			n = n*10 + int(c-'0')
		}
		return n, true
	}
	y, ok1 := num(s[0:4])
	m, ok2 := num(s[5:7])
	d, ok3 := num(s[8:10])
	if !ok1 || !ok2 || !ok3 {
		return Date{}, fmt.Errorf("%w: %q is not YYYY-MM-DD", ErrInvalidDate, s)
	}
	return NewDate(y, time.Month(m), d)
}

// IsZero reports whether d is the zero Date, meaning "no date".
func (d Date) IsZero() bool { return d == Date{} }

// Valid reports whether d exists and its year is within 1..9999.
func (d Date) Valid() bool {
	return d.Year >= minYear && d.Year <= maxYear &&
		d.Month >= time.January && d.Month <= time.December &&
		d.Day >= 1 && d.Day <= DaysIn(d.Year, d.Month)
}

// String returns the date as "YYYY-MM-DD", or "" for the zero Date.
func (d Date) String() string {
	if d.IsZero() {
		return ""
	}
	return fmt.Sprintf("%04d-%02d-%02d", d.Year, int(d.Month), d.Day)
}

// MarshalText implements encoding.TextMarshaler with the String format.
func (d Date) MarshalText() ([]byte, error) { return []byte(d.String()), nil }

// UnmarshalText implements encoding.TextUnmarshaler. An empty input gives
// the zero Date.
func (d *Date) UnmarshalText(b []byte) error {
	if len(b) == 0 {
		*d = Date{}
		return nil
	}
	p, err := ParseDate(string(b))
	if err != nil {
		return err
	}
	*d = p
	return nil
}

// Compare returns -1 if d is before e, 0 if they are the same day, +1 if d
// is after e.
func (d Date) Compare(e Date) int {
	switch {
	case d.Year != e.Year:
		return sign(d.Year - e.Year)
	case d.Month != e.Month:
		return sign(int(d.Month) - int(e.Month))
	default:
		return sign(d.Day - e.Day)
	}
}

// Before reports whether d is before e.
func (d Date) Before(e Date) bool { return d.Compare(e) < 0 }

// After reports whether d is after e.
func (d Date) After(e Date) bool { return d.Compare(e) > 0 }

// AddDays returns the date n days later (earlier when n is negative). The
// result is not Valid if it falls outside years 1..9999.
func (d Date) AddDays(n int) Date { return dateFromDays(d.days() + n) }

// DaysUntil returns the number of days from d to e (negative if e is
// before d).
func (d Date) DaysUntil(e Date) int { return e.days() - d.days() }

// Weekday returns the day of the week.
func (d Date) Weekday() time.Weekday {
	// Day 0 (1970-01-01) was a Thursday.
	return time.Weekday(mod(d.days()+4, 7))
}

// AddMonths returns the same day n months later (earlier when negative).
// When the target month is shorter, the last day of that month is used:
// 31 January plus one month is 28 or 29 February. The result is not Valid
// if it falls outside years 1..9999.
//
// To avoid drift, repeating rules always add k*n months to the anchor
// rather than adding n months to the previous result.
func (d Date) AddMonths(n int) Date {
	y, m := monthFromIndex(monthIndex(d) + n)
	day := d.Day
	if y >= minYear && y <= maxYear {
		day = min(day, DaysIn(y, m))
	}
	return Date{Year: y, Month: m, Day: day}
}

// DaysIn returns the number of days in the month.
func DaysIn(year int, month time.Month) int {
	switch month {
	case time.February:
		if isLeap(year) {
			return 29
		}
		return 28
	case time.April, time.June, time.September, time.November:
		return 30
	default:
		return 31
	}
}

func isLeap(y int) bool { return y%4 == 0 && (y%100 != 0 || y%400 == 0) }

func maxDate(a, b Date) Date {
	if a.After(b) {
		return a
	}
	return b
}

// monthIndex counts months from January of year 0.
func monthIndex(d Date) int { return d.Year*12 + int(d.Month) - 1 }

func monthFromIndex(i int) (int, time.Month) {
	return floorDiv(i, 12), time.Month(mod(i, 12) + 1)
}

// days returns the number of days since 1970-01-01 (proleptic Gregorian),
// after Howard Hinnant's days_from_civil.
func (d Date) days() int {
	y, m := d.Year, int(d.Month)
	if m <= 2 {
		y--
	}
	era := floorDiv(y, 400)
	yoe := y - era*400
	mp := (m + 9) % 12
	doy := (153*mp+2)/5 + d.Day - 1
	doe := yoe*365 + yoe/4 - yoe/100 + doy
	return era*146097 + doe - 719468
}

// dateFromDays is the inverse of days (Hinnant's civil_from_days).
func dateFromDays(z int) Date {
	z += 719468
	era := floorDiv(z, 146097)
	doe := z - era*146097
	yoe := (doe - doe/1460 + doe/36524 - doe/146096) / 365
	y := yoe + era*400
	doy := doe - (365*yoe + yoe/4 - yoe/100)
	mp := (5*doy + 2) / 153
	day := doy - (153*mp+2)/5 + 1
	m := mp + 3
	if mp >= 10 {
		m = mp - 9
	}
	if m <= 2 {
		y++
	}
	return Date{Year: y, Month: time.Month(m), Day: day}
}

func sign(n int) int {
	switch {
	case n < 0:
		return -1
	case n > 0:
		return 1
	default:
		return 0
	}
}

func floorDiv(a, b int) int {
	q := a / b
	if (a%b != 0) && ((a < 0) != (b < 0)) {
		q--
	}
	return q
}

func mod(a, b int) int { return a - floorDiv(a, b)*b }

// ceilDiv divides rounding up; b must be positive.
func ceilDiv(a, b int) int { return -floorDiv(-a, b) }
