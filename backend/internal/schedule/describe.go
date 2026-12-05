package schedule

import (
	"fmt"
	"slices"
	"strconv"
	"strings"
	"time"
)

// Describe restates a schedule as one plain-English sentence, in the
// editor's style:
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
//	The fifth Friday of the month, every month. Months without one are skipped.
//
// A repeating schedule with an end date gets " Until Friday 31 December
// 2027." appended.
func Describe(s Schedule) (string, error) {
	if err := s.Validate(); err != nil {
		return "", err
	}
	var b strings.Builder
	var end Date
	switch s.Kind {
	case OneOffKind:
		switch s.OneOff.Mode {
		case ScheduledDay:
			b.WriteString("Once, on " + LongDate(s.OneOff.Date) + ".")
		case Deadline:
			b.WriteString("Once, by " + LongDate(s.OneOff.Date) + ".")
		default:
			b.WriteString("Once, whenever it gets done.")
		}
	case AfterCompletionKind:
		a := s.AfterCompletion
		b.WriteString(capitalize(every(a.Interval.Every, a.Interval.Unit.String())) +
			", counted from the day it was last done.")
		end = a.End
	case CalendarKind:
		c := s.Calendar
		end = c.End
		switch c.Pattern {
		case EveryInterval:
			b.WriteString(capitalize(every(c.Every, c.Unit.String())) +
				", counted from " + LongDate(c.From) + ".")
		case ChosenWeekdays:
			b.WriteString(weekdayList(c.Weekdays) + ", " + every(c.Every, "week") + ".")
		case DayOfMonth:
			b.WriteString("The " + ordinalNumber(c.DayOfMonth) + " of the month, " + every(c.Every, "month") + ".")
			if c.DayOfMonth > 28 {
				b.WriteString(" In shorter months, the last day.")
			}
		case NthWeekday:
			b.WriteString("The " + ordinalWord(c.Ordinal) + " " + c.Weekday.String() +
				" of the month, " + every(c.Every, "month") + ".")
			if c.Ordinal == 5 {
				b.WriteString(" Months without one are skipped.")
			}
		}
	}
	if !end.IsZero() {
		b.WriteString(" Until " + LongDate(end) + ".")
	}
	return b.String(), nil
}

// Note returns the editor's secondary line under the sentence, or "" when
// there is none.
func Note(s Schedule) (string, error) {
	if err := s.Validate(); err != nil {
		return "", err
	}
	const fixed = "Fixed to the calendar: doing it early or late never moves the next one."
	switch s.Kind {
	case OneOffKind:
		if s.OneOff.Mode == NoDate {
			return "No date. It waits on the list.", nil
		}
		return "", nil
	case AfterCompletionKind:
		return "First due " + LongDate(s.AfterCompletion.FirstDue) +
			". Done early or late, the next one moves with it.", nil
	default:
		if s.Calendar.Pattern == EveryInterval {
			return fixed, nil
		}
		return "Counted from " + LongDate(s.Calendar.From) + ". " + fixed, nil
	}
}

// LongDate formats a date as "Sunday 14 March 2027".
func LongDate(d Date) string {
	return fmt.Sprintf("%s %d %s %d", d.Weekday(), d.Day, d.Month, d.Year)
}

func every(n int, unit string) string {
	if n == 1 {
		return "every " + unit
	}
	return "every " + strconv.Itoa(n) + " " + unit + "s"
}

func capitalize(s string) string { return strings.ToUpper(s[:1]) + s[1:] }

// weekdayList lists weekdays Monday first: "Monday, Wednesday and Friday".
func weekdayList(ws []time.Weekday) string {
	sorted := slices.Clone(ws)
	slices.SortFunc(sorted, func(a, b time.Weekday) int {
		return mod(int(a)+6, 7) - mod(int(b)+6, 7)
	})
	names := make([]string, len(sorted))
	for i, w := range sorted {
		names[i] = w.String()
	}
	if len(names) == 1 {
		return names[0]
	}
	return strings.Join(names[:len(names)-1], ", ") + " and " + names[len(names)-1]
}

func ordinalNumber(n int) string {
	suffix := "th"
	if n%100 < 11 || n%100 > 13 {
		switch n % 10 {
		case 1:
			suffix = "st"
		case 2:
			suffix = "nd"
		case 3:
			suffix = "rd"
		}
	}
	return strconv.Itoa(n) + suffix
}

func ordinalWord(n int) string {
	switch n {
	case 1:
		return "first"
	case 2:
		return "second"
	case 3:
		return "third"
	case 4:
		return "fourth"
	case 5:
		return "fifth"
	default:
		return "last"
	}
}
