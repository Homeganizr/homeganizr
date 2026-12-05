package schedule

// Project returns the dates of a task that fall within [from, to], both
// inclusive, sorted and without repeats, at most limit of them (no limit when
// limit <= 0). open is the task's current open occurrence, after RollForward.
//
//   - Calendar: the open occurrence's date, then every following rule date.
//     Only the first of these is a stored occurrence; the rest are
//     projections.
//   - After completion and one-off: only the open occurrence's date; a later
//     date is not known until the open one is closed. An undated one-off
//     projects nothing.
//
// A paused task, or one with no open occurrence, projects nothing.
func Project(t Task, open *Occurrence, from, to Date, limit int) ([]Date, error) {
	if err := t.Validate(); err != nil {
		return nil, err
	}
	if err := validDay("from", from); err != nil {
		return nil, err
	}
	if err := validDay("to", to); err != nil {
		return nil, err
	}
	if t.Paused || open == nil || open.Due.IsZero() || to.Before(from) {
		return nil, nil
	}
	if err := validDay("open occurrence", open.Due); err != nil {
		return nil, err
	}
	var out []Date
	full := func() bool { return limit > 0 && len(out) >= limit }
	if !open.Due.Before(from) && !open.Due.After(to) {
		out = append(out, open.Due)
	}
	if t.Schedule.Kind != CalendarKind {
		return out, nil
	}
	c := t.Schedule.Calendar
	r, ok := c.after(maxDate(open.Due, from.AddDays(-1)))
	for ok && !r.After(to) && !full() {
		out = append(out, r)
		r, ok = c.after(r)
	}
	return out, nil
}

// Preview returns up to n dates for a schedule as it would run if created on
// today: the editor's "next three dates". Dates before today are left out.
//
//   - One-off: its date (even if past), or nothing when undated.
//   - After completion: FirstDue, then one interval after each previous date,
//     as if each were done on its due day.
//   - Calendar: the first n rule dates on or after max(From, today).
func Preview(s Schedule, today Date, n int) ([]Date, error) {
	if err := s.Validate(); err != nil {
		return nil, err
	}
	if err := validDay("today", today); err != nil {
		return nil, err
	}
	if n <= 0 {
		return nil, nil
	}
	var out []Date
	switch s.Kind {
	case OneOffKind:
		if !s.OneOff.Date.IsZero() {
			out = append(out, s.OneOff.Date)
		}
	case AfterCompletionKind:
		a := s.AfterCompletion
		r, ok := a.FirstDue, true
		if step := a.Interval.fixedDays(); step > 0 && r.Before(today) {
			r = a.Interval.add(r, ceilDiv(r.DaysUntil(today), step))
			ok = r.Valid() && (a.End.IsZero() || !r.After(a.End))
		}
		for ok && len(out) < n {
			if !r.Before(today) {
				out = append(out, r)
			}
			r, ok = a.next(r)
		}
	case CalendarKind:
		r, ok := s.Calendar.onOrAfter(today)
		for ok && len(out) < n {
			out = append(out, r)
			r, ok = s.Calendar.after(r)
		}
	}
	return out, nil
}

// Section is where an open occurrence appears on the Now screen.
type Section int

// Now screen sections. NotNow means the occurrence is not on Now (its date
// is in the future; it shows on Upcoming).
const (
	NotNow Section = iota
	Today
	StillOpen // from earlier days
	AnyTime   // undated one-offs, and deadlines that have not arrived
)

func (s Section) String() string {
	switch s {
	case Today:
		return "today"
	case StillOpen:
		return "still_open"
	case AnyTime:
		return "any_time"
	default:
		return "not_now"
	}
}

// NowSection returns the Now screen section of an open occurrence on today.
// A deadline one-off is in Any time before its deadline and moves to Today
// on the deadline day; any dated occurrence is in Today on its date and in
// Still open after it.
func NowSection(s Schedule, open Occurrence, today Date) Section {
	if open.Due.IsZero() {
		return AnyTime
	}
	switch open.Due.Compare(today) {
	case 0:
		return Today
	case -1:
		return StillOpen
	}
	if s.Kind == OneOffKind && s.OneOff.Mode == Deadline {
		return AnyTime
	}
	return NotNow
}
