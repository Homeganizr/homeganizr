package schedule

import "fmt"

// First returns the first occurrence of a task created on today, or nil when
// the schedule produces none (its end date comes before the first match).
// Call RollForward on the result: a past date may already need closing.
//
//   - One-off: its date, or an undated occurrence.
//   - After completion: FirstDue, as entered, even if it is in the past.
//   - Calendar: the first rule date on or after From and on or after today.
//     A counted-from date in the past chooses the cycle but does not create
//     occurrences before the task existed.
func First(s Schedule, today Date) (*Occurrence, error) {
	if err := s.Validate(); err != nil {
		return nil, err
	}
	if err := validDay("today", today); err != nil {
		return nil, err
	}
	switch s.Kind {
	case OneOffKind:
		return &Occurrence{Due: s.OneOff.Date}, nil
	case AfterCompletionKind:
		return &Occurrence{Due: s.AfterCompletion.FirstDue}, nil
	default:
		return occurrence(s.Calendar.onOrAfter(today))
	}
}

// Next returns the occurrence that follows one dated prevDue once it is
// closed with how (Done, Discarded, Expired or Superseded) on day on. It
// returns nil when the series ends there.
//
//   - One-off: nothing follows.
//   - After completion: one interval after on for Done and Discarded (late
//     or early alike), one interval after prevDue for Expired. Superseded
//     cannot happen to this kind.
//   - Calendar: the first rule date after prevDue, whatever the action and
//     its day. Completing early therefore leaves the following date in place.
//
// Next does not roll forward: for a calendar task the result can already be
// past if prevDue was stale. Act does both.
func Next(s Schedule, prevDue Date, how State, on Date) (*Occurrence, error) {
	if err := s.Validate(); err != nil {
		return nil, err
	}
	if how < Done || how > Superseded {
		return nil, fmt.Errorf("%w: cannot close an occurrence as %s", ErrInvalidTransition, how)
	}
	if s.Kind == OneOffKind {
		return nil, nil
	}
	if err := validDay("previous due date", prevDue); err != nil {
		return nil, err
	}
	if s.Kind == CalendarKind {
		return occurrence(s.Calendar.after(prevDue))
	}
	ac := s.AfterCompletion
	from := prevDue
	switch how {
	case Done, Discarded:
		if err := validDay("action day", on); err != nil {
			return nil, err
		}
		from = on
	case Superseded:
		return nil, fmt.Errorf("%w: an after-completion occurrence is never superseded", ErrInvalidTransition)
	}
	return occurrence(ac.next(from))
}

func (a AfterCompletion) next(from Date) (Date, bool) {
	r := a.Interval.add(from, 1)
	if !r.Valid() || (!a.End.IsZero() && r.After(a.End)) {
		return Date{}, false
	}
	return r, true
}

func occurrence(d Date, ok bool) (*Occurrence, error) {
	if !ok {
		return nil, nil
	}
	return &Occurrence{Due: d}, nil
}

// RollForward brings a task's open occurrence up to date on today and
// returns what must be recorded. It is idempotent: calling it again with the
// returned open occurrence and the same day returns no changes.
//
// Auto-discard: an occurrence whose date is before today expired at the end
// of its day. The next one follows (Next with Expired) and expires in turn
// while it is before today. The result's open occurrence is dated today or
// later, or is nil when the series ended.
//
// Stays until handled: only a calendar occurrence changes. When the next
// rule date has arrived (is on or before today) the open occurrence is
// superseded by it, and so on, so the result's open occurrence is the latest
// rule date on or before today. Other kinds never change.
//
// Long gaps (server off for months): the passed-in open occurrence is always
// closed (Existing true). Occurrences that would have been created and closed
// during the gap are returned with Existing false only when their date is
// within RecordWindowDays before today; older ones are treated as never
// created and are not returned. The work done is bounded whatever the gap.
//
// Paused tasks and tasks without an open occurrence are returned unchanged.
func RollForward(t Task, open *Occurrence, today Date) (Result, error) {
	if err := t.Validate(); err != nil {
		return Result{}, err
	}
	if err := validDay("today", today); err != nil {
		return Result{}, err
	}
	if open == nil {
		return Result{}, nil
	}
	if t.Paused {
		return Result{}, fmt.Errorf("%w: a paused task has no open occurrence", ErrPaused)
	}
	unchanged := Result{Open: open}
	if open.Due.IsZero() {
		if t.Schedule.Kind == OneOffKind && t.Schedule.OneOff.Mode == NoDate {
			return unchanged, nil
		}
		return Result{}, fmt.Errorf("%w: open occurrence has no date", ErrInvalidTransition)
	}
	if err := validDay("open occurrence", open.Due); err != nil {
		return Result{}, err
	}
	windowStart := today.AddDays(-RecordWindowDays)

	if t.Policy == AutoDiscard {
		if !open.Due.Before(today) {
			return unchanged, nil
		}
		res := Result{Closed: []Closed{{Due: open.Due, State: Expired, On: open.Due, Existing: true}}}
		var r Date
		var ok bool
		switch t.Schedule.Kind {
		case OneOffKind:
			return res, nil
		case AfterCompletionKind:
			r, ok = expireAfterCompletion(t.Schedule.AfterCompletion, open.Due, today, windowStart, &res)
		default:
			r, ok = expireCalendar(t.Schedule.Calendar, open.Due, today, windowStart, &res)
		}
		if ok {
			res.Open = &Occurrence{Due: r}
		}
		return res, nil
	}

	if t.Schedule.Kind != CalendarKind {
		return unchanged, nil
	}
	c := t.Schedule.Calendar
	r1, ok := c.after(open.Due)
	if !ok || r1.After(today) {
		return unchanged, nil
	}
	res := Result{Closed: []Closed{{Due: open.Due, State: Superseded, On: r1, Existing: true}}}
	r := r1
	// Skip ahead to the window that can still contain the latest arrived
	// date, so that a dense rule over a long gap costs no more than a year.
	limit := today
	if !c.End.IsZero() && c.End.Before(limit) {
		limit = c.End
	}
	if jumpFrom := limit.AddDays(-RecordWindowDays); r.Before(jumpFrom) {
		if j, ok := c.onOrAfter(jumpFrom); ok && !j.After(today) {
			r = j
		}
	}
	for {
		n, ok := c.after(r)
		if !ok || n.After(today) {
			break
		}
		if !r.Before(windowStart) {
			res.Closed = append(res.Closed, Closed{Due: r, State: Superseded, On: n})
		}
		r = n
	}
	res.Open = &Occurrence{Due: r}
	return res, nil
}

// expireAfterCompletion follows the chain of missed after-completion
// occurrences, each one interval after the previous missed date.
func expireAfterCompletion(a AfterCompletion, missed, today, windowStart Date, res *Result) (Date, bool) {
	r, ok := a.next(missed)
	if step := a.Interval.fixedDays(); ok && step > 0 && r.Before(windowStart) {
		// Days and weeks: jump straight to the window.
		r = a.Interval.add(r, ceilDiv(r.DaysUntil(windowStart), step))
		ok = r.Valid() && (a.End.IsZero() || !r.After(a.End))
	}
	for ok && r.Before(today) {
		if !r.Before(windowStart) {
			res.Closed = append(res.Closed, Closed{Due: r, State: Expired, On: r})
		}
		r, ok = a.next(r)
	}
	return r, ok
}

// expireCalendar expires every rule date before today that follows missed.
func expireCalendar(c Calendar, missed, today, windowStart Date, res *Result) (Date, bool) {
	r, ok := c.after(missed)
	if ok && r.Before(windowStart) {
		r, ok = c.onOrAfter(windowStart)
	}
	for ok && r.Before(today) {
		res.Closed = append(res.Closed, Closed{Due: r, State: Expired, On: r})
		r, ok = c.after(r)
	}
	return r, ok
}

// Act records a member completing (Done) or discarding (Discarded) the
// task's open occurrence on today, and returns the next open occurrence.
// Any open occurrence may be acted on, early or late, whatever the miss
// policy. The next occurrence is rolled forward on today, so for a stale
// calendar occurrence the dates in between are closed as well (with
// Existing false).
//
// Call RollForward before showing or acting on an occurrence, so that the
// occurrence acted on is the current one.
func Act(t Task, open Occurrence, how State, today Date) (Result, error) {
	if err := t.Validate(); err != nil {
		return Result{}, err
	}
	if how != Done && how != Discarded {
		return Result{}, fmt.Errorf("%w: a member can only complete or discard, not %s", ErrInvalidTransition, how)
	}
	if t.Paused {
		return Result{}, ErrPaused
	}
	if err := validDay("today", today); err != nil {
		return Result{}, err
	}
	res := Result{Closed: []Closed{{Due: open.Due, State: how, On: today, Existing: true}}}
	if open.Due.IsZero() && t.Schedule.Kind != OneOffKind {
		return Result{}, fmt.Errorf("%w: open occurrence has no date", ErrInvalidTransition)
	}
	next, err := Next(t.Schedule, open.Due, how, today)
	if err != nil || next == nil {
		return res, err
	}
	rolled, err := RollForward(t, next, today)
	if err != nil {
		return Result{}, err
	}
	for _, cl := range rolled.Closed {
		cl.Existing = false // next was never stored
		res.Closed = append(res.Closed, cl)
	}
	res.Open = rolled.Open
	return res, nil
}

// Pause pauses a repeating task on today. The open occurrence is first rolled
// forward, then whatever is still open is closed silently as Discarded on
// today. The result has no open occurrence.
func Pause(t Task, open *Occurrence, today Date) (Result, error) {
	if err := t.Validate(); err != nil {
		return Result{}, err
	}
	if !t.Schedule.Kind.Repeating() {
		return Result{}, ErrNotRepeating
	}
	if t.Paused {
		return Result{}, ErrPaused
	}
	res, err := RollForward(t, open, today)
	if err != nil {
		return Result{}, err
	}
	if res.Open != nil {
		res.Closed = append(res.Closed, Closed{
			Due: res.Open.Due, State: Discarded, On: today, Existing: len(res.Closed) == 0,
		})
		res.Open = nil
	}
	return res, nil
}

// Resume resumes a paused repeating task on today and returns its new open
// occurrence (nil when the end date has passed). t.Paused must be true.
//
//   - Calendar: the first rule date on or after today.
//   - After completion: today.
func Resume(t Task, today Date) (Result, error) {
	if err := t.Validate(); err != nil {
		return Result{}, err
	}
	if !t.Schedule.Kind.Repeating() {
		return Result{}, ErrNotRepeating
	}
	if !t.Paused {
		return Result{}, ErrNotPaused
	}
	if err := validDay("today", today); err != nil {
		return Result{}, err
	}
	if t.Schedule.Kind == CalendarKind {
		d, ok := t.Schedule.Calendar.onOrAfter(today)
		if !ok {
			return Result{}, nil
		}
		return Result{Open: &Occurrence{Due: d}}, nil
	}
	if end := t.Schedule.AfterCompletion.End; !end.IsZero() && today.After(end) {
		return Result{}, nil
	}
	return Result{Open: &Occurrence{Due: today}}, nil
}
