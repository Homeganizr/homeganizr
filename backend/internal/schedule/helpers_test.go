package schedule

import "time"

// day parses an ISO date, or returns the zero Date for "".
func day(s string) Date {
	if s == "" {
		return Date{}
	}
	d, err := ParseDate(s)
	if err != nil {
		panic(err)
	}
	return d
}

func days(ss ...string) []Date {
	if len(ss) == 0 {
		return nil
	}
	out := make([]Date, len(ss))
	for i, s := range ss {
		out[i] = day(s)
	}
	return out
}

func occ(s string) *Occurrence { return &Occurrence{Due: day(s)} }

func oneOff(mode OneOffMode, date string) Schedule {
	return Schedule{Kind: OneOffKind, OneOff: OneOff{Mode: mode, Date: day(date)}}
}

func afterDone(every int, u Unit, first string) Schedule {
	return Schedule{Kind: AfterCompletionKind, AfterCompletion: AfterCompletion{
		Interval: Interval{Every: every, Unit: u}, FirstDue: day(first),
	}}
}

func calInterval(every int, u Unit, from string) Schedule {
	return Schedule{Kind: CalendarKind, Calendar: Calendar{
		Pattern: EveryInterval, Every: every, Unit: u, From: day(from),
	}}
}

func calWeekdays(every int, from string, ws ...time.Weekday) Schedule {
	return Schedule{Kind: CalendarKind, Calendar: Calendar{
		Pattern: ChosenWeekdays, Every: every, Weekdays: ws, From: day(from),
	}}
}

func calDayOfMonth(dom, every int, from string) Schedule {
	return Schedule{Kind: CalendarKind, Calendar: Calendar{
		Pattern: DayOfMonth, Every: every, DayOfMonth: dom, From: day(from),
	}}
}

func calNth(ordinal int, wd time.Weekday, every int, from string) Schedule {
	return Schedule{Kind: CalendarKind, Calendar: Calendar{
		Pattern: NthWeekday, Every: every, Ordinal: ordinal, Weekday: &wd, From: day(from),
	}}
}

func withEnd(s Schedule, end string) Schedule {
	switch s.Kind {
	case AfterCompletionKind:
		s.AfterCompletion.End = day(end)
	case CalendarKind:
		s.Calendar.End = day(end)
	}
	return s
}

func task(s Schedule, p MissPolicy) Task { return Task{Schedule: s, Policy: p} }

func paused(t Task) Task {
	t.Paused = true
	return t
}

func ptr[T any](v T) *T { return &v }

// seenOf is the date a member saw when the screen showed open.
func seenOf(open *Occurrence) Date {
	if open == nil {
		return Date{}
	}
	return open.Due
}
