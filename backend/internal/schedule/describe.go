package schedule

import (
	"fmt"
	"slices"
	"strings"
	"time"

	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

// Describe restates a schedule as plain sentences in the language, in the
// editor's style. In English:
//
//	Once, on Saturday 12 December 2026.
//	Once, by Sunday 14 March 2027.
//	Once, whenever it gets done.
//	Every month, counted from the day it was last done.
//	Every 2 weeks, counted from Sunday 1 March 2026.
//	Monday and Thursday, every week.
//	The 15th of the month, every 2 months.
//	The 31st of the month, every month. In shorter months, the last day.
//	The first Wednesday of the month, every 3 months.
//	The last Friday of the month, every month.
//
// A repeating schedule with an end date gets " Until Friday 31 December
// 2027." appended.
//
// Each pattern is one whole message of the i18n catalogue, with named
// placeholders, so a translation sets its own word order and agreement. A
// pattern that repeats "every N" is one plural message per unit, keyed on N,
// so the sentence for N = 1 can be worded differently as a whole ("Tous les
// samedis." against "Le samedi, toutes les 2 semaines."). A language
// the catalogue does not have, or a message it does not have yet, falls back
// to English, and then the whole sentence does, dates and weekday names
// included (see i18n.Compose). Each sentence starts with a capital letter,
// whatever the message begins with.
func Describe(s Schedule, lang language.Tag) (string, error) {
	if err := s.Validate(); err != nil {
		return "", err
	}
	var sentences []string
	add := func(build func(c *i18n.Composer) string) {
		sentences = append(sentences, i18n.Compose(lang, func(c *i18n.Composer) string {
			return i18n.Capitalize(c.Language(), build(c))
		}))
	}
	var end Date
	switch s.Kind {
	case OneOffKind:
		switch s.OneOff.Mode {
		case ScheduledDay:
			add(func(c *i18n.Composer) string {
				return c.Render(i18n.ScheduleOnceOn, i18n.Data{"Date": longDate(c, s.OneOff.Date)})
			})
		case Deadline:
			add(func(c *i18n.Composer) string {
				return c.Render(i18n.ScheduleOnceBy, i18n.Data{"Date": longDate(c, s.OneOff.Date)})
			})
		default:
			add(func(c *i18n.Composer) string { return c.Render(i18n.ScheduleOnceWhenever, nil) })
		}
	case AfterCompletionKind:
		a := s.AfterCompletion
		add(func(c *i18n.Composer) string {
			return c.RenderPlural(afterCompletionMessage(a.Interval.Unit), a.Interval.Every, nil)
		})
		end = a.End
	case CalendarKind:
		c := s.Calendar
		end = c.End
		switch c.Pattern {
		case EveryInterval:
			add(func(p *i18n.Composer) string {
				return p.RenderPlural(intervalMessage(c.Unit), c.Every, i18n.Data{"Date": longDate(p, c.From)})
			})
		case ChosenWeekdays:
			add(func(p *i18n.Composer) string {
				return p.RenderPlural(i18n.ScheduleWeekdays, c.Every, i18n.Data{
					"Weekdays":          weekdayList(p, c.Weekdays, p.WeekdayName),
					"WeekdaysRecurring": weekdayList(p, c.Weekdays, p.WeekdayRecurringName),
					"WeekdaysPlural":    weekdayList(p, c.Weekdays, p.WeekdayPluralName),
				})
			})
		case DayOfMonth:
			add(func(p *i18n.Composer) string {
				return p.RenderPlural(i18n.ScheduleDayOfMonth, c.Every, i18n.Data{
					"Day":        c.DayOfMonth,
					"DayOrdinal": p.DayOrdinal(c.DayOfMonth),
				})
			})
			if c.DayOfMonth > 28 {
				add(func(p *i18n.Composer) string { return p.Render(i18n.ScheduleShorterMonths, nil) })
			}
		case NthWeekday:
			add(func(p *i18n.Composer) string {
				return p.RenderPlural(nthWeekdayMessage(c.Ordinal), c.Every, i18n.Data{"Weekday": p.WeekdayName(*c.Weekday)})
			})
		}
	}
	if !end.IsZero() {
		add(func(c *i18n.Composer) string {
			return c.Render(i18n.ScheduleUntil, i18n.Data{"Date": longDate(c, end)})
		})
	}
	return strings.Join(sentences, " "), nil
}

// Note returns the editor's secondary line under the sentence, in the
// language, or "" when there is none.
func Note(s Schedule, lang language.Tag) (string, error) {
	if err := s.Validate(); err != nil {
		return "", err
	}
	var sentences []string
	add := func(id i18n.MessageID, date Date) {
		sentences = append(sentences, i18n.Compose(lang, func(c *i18n.Composer) string {
			var data i18n.Data
			if !date.IsZero() {
				data = i18n.Data{"Date": longDate(c, date)}
			}
			return i18n.Capitalize(c.Language(), c.Render(id, data))
		}))
	}
	switch s.Kind {
	case OneOffKind:
		if s.OneOff.Mode == NoDate {
			add(i18n.ScheduleNoteWhenever, Date{})
		}
	case AfterCompletionKind:
		add(i18n.ScheduleNoteAfterCompletion, s.AfterCompletion.FirstDue)
	default:
		if s.Calendar.Pattern != EveryInterval {
			add(i18n.ScheduleNoteCountedFrom, s.Calendar.From)
		}
		add(i18n.ScheduleNoteFixed, Date{})
	}
	return strings.Join(sentences, " "), nil
}

// LongDate formats a date to be read inside a sentence: "Sunday 14 March
// 2027" in English. It is not capitalised: in French and Spanish the
// weekday is lowercase there.
func LongDate(d Date, lang language.Tag) string {
	return i18n.Compose(lang, func(c *i18n.Composer) string { return longDate(c, d).String() })
}

// longDate is LongDate as a piece of a composed sentence.
func longDate(c *i18n.Composer, d Date) fmt.Stringer {
	return c.Piece(i18n.DateLong, i18n.Data{
		"Weekday":    c.WeekdayName(d.Weekday()),
		"Day":        d.Day,
		"DayOrdinal": c.DayOrdinal(d.Day),
		"Month":      c.MonthName(d.Month),
		"Year":       d.Year,
	})
}

// afterCompletionMessage is the repeats-after-completion sentence for the
// unit.
func afterCompletionMessage(u Unit) i18n.MessageID {
	switch u {
	case Weeks:
		return i18n.ScheduleAfterCompletionWeek
	case Months:
		return i18n.ScheduleAfterCompletionMonth
	case Years:
		return i18n.ScheduleAfterCompletionYear
	default:
		return i18n.ScheduleAfterCompletionDay
	}
}

// intervalMessage is the calendar "every N units from a date" sentence for
// the unit.
func intervalMessage(u Unit) i18n.MessageID {
	switch u {
	case Weeks:
		return i18n.ScheduleIntervalWeek
	case Months:
		return i18n.ScheduleIntervalMonth
	case Years:
		return i18n.ScheduleIntervalYear
	default:
		return i18n.ScheduleIntervalDay
	}
}

func nthWeekdayMessage(ordinal int) i18n.MessageID {
	switch ordinal {
	case 1:
		return i18n.ScheduleNthFirst
	case 2:
		return i18n.ScheduleNthSecond
	case 3:
		return i18n.ScheduleNthThird
	case 4:
		return i18n.ScheduleNthFourth
	default:
		return i18n.ScheduleNthLast
	}
}

// weekdayList lists weekdays Monday first, each named by name, joined as the
// language joins a list: "Monday, Wednesday and Friday".
func weekdayList(c *i18n.Composer, ws []time.Weekday, name func(time.Weekday) fmt.Stringer) fmt.Stringer {
	sorted := slices.Clone(ws)
	slices.SortFunc(sorted, func(a, b time.Weekday) int {
		return mod(int(a)+6, 7) - mod(int(b)+6, 7)
	})
	names := make([]fmt.Stringer, len(sorted))
	for i, w := range sorted {
		names[i] = name(w)
	}
	return c.List(names)
}
