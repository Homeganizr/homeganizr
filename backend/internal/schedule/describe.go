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
// to English, and then the whole text does (every sentence, dates and
// weekday names included), never some sentences in one language and some in
// another (see i18n.Compose). Each sentence starts with a capital letter,
// whatever the message begins with.
func Describe(s Schedule, lang language.Tag) (string, error) {
	return DescribeAt(s, TimeOfDay{}, i18n.H24, lang)
}

// DescribeAt is Describe for a task with a time of day (none when at is
// zero), written in the time format clock:
//
//	Once, on Saturday 12 December 2026, at 8:00 AM.
//	Once, by Sunday 14 March 2027, at 17:30.
//	Every month, counted from the day it was last done. At 8:00 AM.
//
// A one-off sentence with a date carries the time whole; a repeating
// schedule gets " At <time>." after its rule (and after "In shorter months,
// the last day."), before " Until <date>.". A one-off task with no date has
// no time: at is refused there with ErrInvalidTimeOfDay. The time is written
// as given, whatever the time zone does that day.
func DescribeAt(s Schedule, at TimeOfDay, clock i18n.TimeFormat, lang language.Tag) (string, error) {
	if err := s.Validate(); err != nil {
		return "", err
	}
	if !at.IsZero() && s.Kind == OneOffKind && s.OneOff.Mode == NoDate {
		return "", fmt.Errorf("%w: a one-off task with no date has no time", ErrInvalidTimeOfDay)
	}
	// One Compose for the whole text: if any message of any of its sentences
	// is missing in the language, all of it is English.
	return i18n.Compose(lang, func(c *i18n.Composer) string {
		var sentences []string
		add := func(sentence string) {
			sentences = append(sentences, i18n.Capitalize(c.Language(), sentence))
		}
		var end Date
		var timeShown bool
		atTime := func() fmt.Stringer { return c.TimeOfDay(at.Hour(), at.Minute(), clock) }
		switch s.Kind {
		case OneOffKind:
			timeShown = true
			switch {
			case s.OneOff.Mode == ScheduledDay && !at.IsZero():
				add(c.Render(i18n.ScheduleOnceOnAt, i18n.Data{"Date": longDate(c, s.OneOff.Date), "Time": atTime()}))
			case s.OneOff.Mode == ScheduledDay:
				add(c.Render(i18n.ScheduleOnceOn, i18n.Data{"Date": longDate(c, s.OneOff.Date)}))
			case s.OneOff.Mode == Deadline && !at.IsZero():
				add(c.Render(i18n.ScheduleOnceByAt, i18n.Data{"Date": longDate(c, s.OneOff.Date), "Time": atTime()}))
			case s.OneOff.Mode == Deadline:
				add(c.Render(i18n.ScheduleOnceBy, i18n.Data{"Date": longDate(c, s.OneOff.Date)}))
			default:
				add(c.Render(i18n.ScheduleOnceWhenever, nil))
			}
		case AfterCompletionKind:
			a := s.AfterCompletion
			add(c.RenderPlural(afterCompletionMessage(a.Interval.Unit), a.Interval.Every, nil))
			end = a.End
		case CalendarKind:
			cal := s.Calendar
			end = cal.End
			switch cal.Pattern {
			case EveryInterval:
				add(c.RenderPlural(intervalMessage(cal.Unit), cal.Every, i18n.Data{"Date": longDate(c, cal.From)}))
			case ChosenWeekdays:
				add(c.RenderPlural(i18n.ScheduleWeekdays, cal.Every, i18n.Data{
					"Weekdays":          weekdayList(c, cal.Weekdays, c.WeekdayName),
					"WeekdaysRecurring": weekdayList(c, cal.Weekdays, c.WeekdayRecurringName),
					"WeekdaysPlural":    weekdayList(c, cal.Weekdays, c.WeekdayPluralName),
				}))
			case DayOfMonth:
				add(c.RenderPlural(i18n.ScheduleDayOfMonth, cal.Every, i18n.Data{
					"Day":        cal.DayOfMonth,
					"DayOrdinal": c.DayOrdinal(cal.DayOfMonth),
				}))
				if cal.DayOfMonth > 28 {
					add(c.Render(i18n.ScheduleShorterMonths, nil))
				}
			case NthWeekday:
				add(c.RenderPlural(nthWeekdayMessage(cal.Ordinal), cal.Every, i18n.Data{"Weekday": c.WeekdayName(*cal.Weekday)}))
			}
		}
		if !at.IsZero() && !timeShown {
			add(c.Render(i18n.ScheduleAt, i18n.Data{"Time": atTime()}))
		}
		if !end.IsZero() {
			add(c.Render(i18n.ScheduleUntil, i18n.Data{"Date": longDate(c, end)}))
		}
		return strings.Join(sentences, " ")
	}), nil
}

// Note returns the editor's secondary line under the sentence, in the
// language, or "" when there is none. Like Describe, it is all in one
// language.
func Note(s Schedule, lang language.Tag) (string, error) {
	if err := s.Validate(); err != nil {
		return "", err
	}
	return i18n.Compose(lang, func(c *i18n.Composer) string {
		var sentences []string
		add := func(id i18n.MessageID, date Date) {
			var data i18n.Data
			if !date.IsZero() {
				data = i18n.Data{"Date": longDate(c, date)}
			}
			sentences = append(sentences, i18n.Capitalize(c.Language(), c.Render(id, data)))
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
		return strings.Join(sentences, " ")
	}), nil
}

// LongDate formats a date to be read inside a sentence: "Sunday 14 March
// 2027" in English. It is not capitalised: in French and Spanish the
// weekday is lowercase there. A date that does not exist (the zero Date, a
// 30 February) gives "".
func LongDate(d Date, lang language.Tag) string {
	if !d.Valid() {
		return ""
	}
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
