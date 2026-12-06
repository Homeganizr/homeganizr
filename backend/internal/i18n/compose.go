package i18n

import (
	"fmt"
	"time"

	"golang.org/x/text/language"
)

// Compose builds one text out of several messages: a sentence that holds a
// date, a list of weekday names, a nested phrase. build renders the text
// through the Composer it is given. If any message the text shows is missing
// in the language, build is run again with English, so the text is never
// half in one language and half in another ("Lundi et jeudi, every week.").
// The catalogue tests keep this from happening in a release; this is the
// safety net.
//
// build must render every message through the Composer, and may be run
// twice.
func Compose(tag language.Tag, build func(c *Composer) string) string {
	c := &Composer{tag: Normalize(tag)}
	out := build(c)
	if !c.missing || c.tag == English {
		return out
	}
	return build(&Composer{tag: English})
}

// A Composer renders the messages of one composed text in one language, and
// notes whether one of them fell back to English. See Compose.
//
// The pieces placed inside a message (Piece, the weekday and month names,
// List) are rendered only when that message prints them: a translation that
// leaves a placeholder out does not depend on its piece, so a piece missing
// in the language but not shown changes nothing.
type Composer struct {
	tag     language.Tag
	missing bool
}

// Language is the language the text is rendered in. Use it for anything else
// the text depends on, such as Capitalize.
func (c *Composer) Language() language.Tag { return c.tag }

// Render is the package's Render, in the Composer's language. The data may
// hold pieces.
func (c *Composer) Render(id MessageID, data Data) string {
	return c.note(renderReporting(c.tag, id, nil, data))
}

// RenderPlural is the package's RenderPlural, in the Composer's language.
func (c *Composer) RenderPlural(id MessageID, count int, data Data) string {
	return c.note(renderReporting(c.tag, id, count, data))
}

// Piece is a message to be placed inside another one, as a value of its
// data. It is rendered when the outer message prints it.
func (c *Composer) Piece(id MessageID, data Data) fmt.Stringer {
	return piece{c: c, id: id, data: data}
}

// WeekdayName is the package's WeekdayName, as a piece.
func (c *Composer) WeekdayName(w time.Weekday) fmt.Stringer { return c.Piece(weekdayIDs[w], nil) }

// WeekdayRecurringName is the package's WeekdayRecurringName, as a piece.
func (c *Composer) WeekdayRecurringName(w time.Weekday) fmt.Stringer {
	return c.Piece(weekdayRecurringIDs[w], nil)
}

// WeekdayPluralName is the package's WeekdayPluralName, as a piece.
func (c *Composer) WeekdayPluralName(w time.Weekday) fmt.Stringer {
	return c.Piece(weekdayPluralIDs[w], nil)
}

// MonthName is the package's MonthName, as a piece.
func (c *Composer) MonthName(m time.Month) fmt.Stringer { return c.Piece(monthIDs[m-1], nil) }

// DayOrdinal is the package's DayOrdinal, as a piece.
func (c *Composer) DayOrdinal(day int) fmt.Stringer { return c.Piece(dayOrdinalIDs[day-1], nil) }

// List is the package's List, as a piece; the items are usually pieces too.
func (c *Composer) List(items []fmt.Stringer) fmt.Stringer {
	switch len(items) {
	case 0:
		return literal("")
	case 1:
		return items[0]
	case 2:
		return c.Piece(ListPair, Data{"First": items[0], "Rest": items[1]})
	}
	n := len(items)
	out := c.Piece(ListEnd, Data{"First": items[n-2], "Rest": items[n-1]})
	for i := n - 3; i >= 0; i-- {
		out = c.Piece(ListMiddle, Data{"First": items[i], "Rest": out})
	}
	return out
}

func (c *Composer) note(s string, inLanguage bool) string {
	if !inLanguage {
		c.missing = true
	}
	return s
}

// piece is a message rendered when printed (text/template prints a
// fmt.Stringer with its String method).
type piece struct {
	c    *Composer
	id   MessageID
	data Data
}

func (p piece) String() string { return p.c.Render(p.id, p.data) }

// literal is text that needs no translation, as a piece.
type literal string

func (l literal) String() string { return string(l) }
