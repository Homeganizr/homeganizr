package i18n

import (
	"fmt"

	"golang.org/x/text/language"
)

// TimeFormat is how a time of day is written: on a 12-hour clock ("8:00 AM")
// or a 24-hour one ("08:00"). Its values are the contract's.
type TimeFormat string

const (
	H12 TimeFormat = "h12"
	H24 TimeFormat = "h24"
)

// DefaultTimeFormat is the time format of a language, for a member who has
// not chosen one: 12-hour in English, 24-hour in French and Spanish.
func DefaultTimeFormat(tag language.Tag) TimeFormat {
	if Normalize(tag) == English {
		return H12
	}
	return H24
}

// TimeOfDay writes the time hour:minute (0 to 23, 0 to 59) in the language,
// in the time format f (24-hour unless f is H12). It is not capitalised.
func TimeOfDay(tag language.Tag, hour, minute int, f TimeFormat) string {
	return Compose(tag, func(c *Composer) string { return c.TimeOfDay(hour, minute, f).String() })
}

// TimeOfDay is the package's TimeOfDay, as a piece. Every form of the time
// is offered to the message: {{.Hour}} without a leading zero and {{.Hour2}}
// with one (on the message's own clock: 1 to 12 on a 12-hour clock, 0 to 23
// on a 24-hour one), and {{.Minute}}, always two digits.
func (c *Composer) TimeOfDay(hour, minute int, f TimeFormat) fmt.Stringer {
	id := TimeH24
	h := hour
	if f == H12 {
		id = TimeH12AM
		if hour >= 12 {
			id = TimeH12PM
		}
		h = hour % 12
		if h == 0 {
			h = 12
		}
	}
	return c.Piece(id, Data{
		"Hour":   fmt.Sprintf("%d", h),
		"Hour2":  fmt.Sprintf("%02d", h),
		"Minute": fmt.Sprintf("%02d", minute),
	})
}
