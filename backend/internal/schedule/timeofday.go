package schedule

import (
	"errors"
	"fmt"
)

// ErrInvalidTimeOfDay reports a time of day that is not written HH:MM, or
// lies outside 00:00 to 23:59.
var ErrInvalidTimeOfDay = errors.New("invalid time of day")

// minutesPerDay is the number of minutes from 00:00 to 23:59, plus one.
const minutesPerDay = 24 * 60

// TimeOfDay is a time within a day, to the minute, on a wall clock: the time
// a member gave a task, in the household's time zone. Like Date, it holds no
// zone; DueMoment places it in one. The zero TimeOfDay means "no time", so
// 00:00 is a time like any other.
type TimeOfDay struct {
	// minute is the minutes since 00:00, plus one; 0 is no time.
	minute int
}

// NewTimeOfDay returns the time hour:minute, or ErrInvalidTimeOfDay outside
// 00:00 to 23:59.
func NewTimeOfDay(hour, minute int) (TimeOfDay, error) {
	if hour < 0 || hour > 23 || minute < 0 || minute > 59 {
		return TimeOfDay{}, fmt.Errorf("%w: %02d:%02d is not between 00:00 and 23:59", ErrInvalidTimeOfDay, hour, minute)
	}
	return TimeOfDay{minute: hour*60 + minute + 1}, nil
}

// ParseTimeOfDay parses a time written "HH:MM" on a 24-hour clock, two
// digits each: "08:00", "23:59". Nothing else is accepted: no seconds, no
// single-digit hour, no AM or PM.
func ParseTimeOfDay(s string) (TimeOfDay, error) {
	if len(s) != 5 || s[2] != ':' {
		return TimeOfDay{}, fmt.Errorf("%w: not HH:MM", ErrInvalidTimeOfDay)
	}
	digit := func(c byte) (int, bool) { return int(c - '0'), c >= '0' && c <= '9' }
	h1, ok1 := digit(s[0])
	h2, ok2 := digit(s[1])
	m1, ok3 := digit(s[3])
	m2, ok4 := digit(s[4])
	if !ok1 || !ok2 || !ok3 || !ok4 {
		return TimeOfDay{}, fmt.Errorf("%w: not HH:MM", ErrInvalidTimeOfDay)
	}
	return NewTimeOfDay(h1*10+h2, m1*10+m2)
}

// IsZero reports whether t is the zero TimeOfDay, meaning "no time".
func (t TimeOfDay) IsZero() bool { return t.minute == 0 }

// Hour is the hour, 0 to 23 (0 for no time).
func (t TimeOfDay) Hour() int { return max(t.minute-1, 0) / 60 }

// Minute is the minute within the hour, 0 to 59 (0 for no time).
func (t TimeOfDay) Minute() int { return max(t.minute-1, 0) % 60 }

// String returns the time as "HH:MM", or "" for no time.
func (t TimeOfDay) String() string {
	if t.IsZero() {
		return ""
	}
	return fmt.Sprintf("%02d:%02d", t.Hour(), t.Minute())
}

// Compare returns -1 if t is earlier in the day than u, 0 if they are the
// same, +1 if t is later. No time comes after every time, as a task without
// one is due at the very end of its day.
func (t TimeOfDay) Compare(u TimeOfDay) int {
	key := func(x TimeOfDay) int {
		if x.IsZero() {
			return minutesPerDay + 1
		}
		return x.minute
	}
	return sign(key(t) - key(u))
}
