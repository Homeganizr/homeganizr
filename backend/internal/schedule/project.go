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

// Preview returns up to n dates for a task as it would run if created on
// today: the editor's "next three dates". It starts from Create, so it shows
// exactly what saving would do, and returns Create's error when saving
// would be refused (such as a first due date in the past).
//
//   - One-off: its date, or nothing when undated.
//   - After completion: the first due date, then one interval after each
//     previous date, as if each were done on its due day.
//   - Calendar: the first occurrence, then the following rule dates.
//
// It is the preview of a new task. The preview of an edit is PreviewEdit.
//
// A paused task previews the dates it would have if it were resumed today
// (the rules of Resume); it stays paused.
func Preview(t Task, today Date, n int) ([]Date, error) {
	var res Result
	var err error
	if t.Paused {
		res, err = Resume(t, today)
	} else {
		res, err = Create(t, today)
	}
	if err != nil {
		return nil, err
	}
	return follow(t.Schedule, res.Open, n), nil
}

// PreviewEdit returns up to n dates for a task as it would be once the edit
// of old (with its stored open occurrence open) into updated is saved on
// today. It starts from Edit, so it shows exactly what saving would do and
// returns Edit's error when saving would be refused.
//
// The dates start from the occurrence that would be open after the edit: the
// kept one when only the interval or the end date of a repeats-after-
// completion task changed, the new one for any other schedule change. A
// paused task previews the dates it would have if it were resumed today (the
// rules of Resume); it stays paused.
func PreviewEdit(old Task, open *Occurrence, updated Task, today Date, n int) ([]Date, error) {
	res, err := Edit(old, open, updated, today)
	if err != nil {
		return nil, err
	}
	if updated.Paused {
		res, err = Resume(updated, today)
		if err != nil {
			return nil, err
		}
	}
	return follow(updated.Schedule, res.Open, n), nil
}

// follow lists up to n dates starting at open and continuing under s, each
// occurrence of a repeats-after-completion task assumed done on its due day.
func follow(s Schedule, open *Occurrence, n int) []Date {
	if n <= 0 || open == nil || open.Due.IsZero() {
		return nil
	}
	out := []Date{open.Due}
	r := open.Due
	for len(out) < n {
		var ok bool
		switch s.Kind {
		case AfterCompletionKind:
			r, ok = s.AfterCompletion.next(r)
		case CalendarKind:
			r, ok = s.Calendar.after(r)
		}
		if !ok {
			break
		}
		out = append(out, r)
	}
	return out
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

// NowSection returns the Now screen section of a task's open occurrence on
// today (NotNow when open is nil). A deadline one-off is in Any time before
// its deadline and moves to Today on the deadline day; any dated occurrence
// is in Today on its date and in Still open after it.
func NowSection(t Task, open *Occurrence, today Date) Section {
	if open == nil {
		return NotNow
	}
	s := t.Schedule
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
