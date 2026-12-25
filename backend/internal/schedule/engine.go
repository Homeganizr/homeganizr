package schedule

import (
	"fmt"
	"slices"
	"time"
)

// ResolveNewSchedule converts a new task's last-done day to a first due
// date. The result contains only the canonical fields that can be stored.
func ResolveNewSchedule(s Schedule, today Date) (Schedule, error) {
	a := s.AfterCompletion
	if s.Kind != AfterCompletionKind || a.LastDone.IsZero() {
		return s, nil
	}
	if !a.FirstDue.IsZero() {
		return Schedule{}, invalid("afterCompletion.lastDone", LastDoneWithFirstDue)
	}
	if err := validDay("today", today); err != nil {
		return Schedule{}, err
	}
	if !a.LastDone.Valid() {
		return Schedule{}, invalid("afterCompletion.lastDone", LastDoneInvalid)
	}
	if !a.LastDone.Before(today) {
		return Schedule{}, invalid("afterCompletion.lastDone", LastDoneNotEarlier)
	}
	if err := a.Interval.validate("afterCompletion.interval"); err != nil {
		return Schedule{}, err
	}
	a.FirstDue = a.Interval.add(a.LastDone, 1)
	if !a.FirstDue.Valid() {
		return Schedule{}, invalid("afterCompletion.lastDone", LastDoneDueInvalid)
	}
	if a.FirstDue.Before(today) {
		return Schedule{}, invalid("afterCompletion.lastDone", LastDoneDuePast)
	}
	a.LastDone = Date{}
	s.AfterCompletion = a
	return s, nil
}

// Create starts a new task on today and returns its first open occurrence,
// which is always set. It is the single entry point for a new task.
//
// Besides Validate, Create applies the rules that depend on today ("No
// dates in the past when creating"), each failure a *ValidationError naming
// the field:
//
//   - one-off: a scheduled day or deadline must be today or later
//     ("oneOff.date");
//   - after completion: the first due date must be today or later
//     ("afterCompletion.firstDue");
//   - calendar: the counted-from date may be in the past, but the rule must
//     give at least one date between today and the end date
//     ("calendar.end").
//
// A new task cannot be paused ("paused"). The first occurrence is:
//
//   - one-off: its date, or an undated occurrence;
//   - after completion: the first due date;
//   - calendar: the first rule date on or after both the counted-from date
//     and today.
//
// Every Closed entry has Existing false, since nothing is stored yet. With
// the rules above there are none; the field is kept so that the Result has
// the same meaning as everywhere else.
func Create(t Task, today Date) (Result, error) {
	if err := t.Validate(); err != nil {
		return Result{}, err
	}
	if t.Paused {
		return Result{}, invalid("paused", PausedNew)
	}
	open, err := firstForNew(t.Schedule, today)
	if err != nil {
		return Result{}, err
	}
	res, err := RollForward(t, open, today)
	if err != nil {
		return Result{}, err
	}
	for i := range res.Closed {
		res.Closed[i].Existing = false
	}
	return res, nil
}

// firstForNew checks the creation rules for s on today and returns its first
// occurrence, never nil.
func firstForNew(s Schedule, today Date) (*Occurrence, error) {
	if err := validDay("today", today); err != nil {
		return nil, err
	}
	switch s.Kind {
	case OneOffKind:
		if s.OneOff.Mode != NoDate && s.OneOff.Date.Before(today) {
			return nil, invalid("oneOff.date", OneOffDatePast)
		}
	case AfterCompletionKind:
		if s.AfterCompletion.FirstDue.Before(today) {
			return nil, invalid("afterCompletion.firstDue", FirstDuePast)
		}
	}
	open := first(s, today)
	if open == nil {
		return nil, invalid("calendar.end", NoDateBeforeEnd)
	}
	return open, nil
}

// first returns the first occurrence of a valid schedule started on today,
// or nil when there is none (a calendar rule whose end date comes before its
// first date on or after today).
func first(s Schedule, today Date) *Occurrence {
	switch s.Kind {
	case OneOffKind:
		return &Occurrence{Due: s.OneOff.Date}
	case AfterCompletionKind:
		return &Occurrence{Due: s.AfterCompletion.FirstDue}
	default:
		return occurrence(s.Calendar.onOrAfter(today))
	}
}

// Edit applies an edit of a task on today. old is the task as stored, open
// its stored open occurrence (nil when it has none) and updated the task as
// edited. Pausing and resuming are not edits: old and updated must have the
// same Paused value (Pause and Resume do that).
//
// The open occurrence is first rolled forward under old, so that what had
// already expired or been superseded is recorded as such. Then:
//
//   - The schedule changed: the open occurrence is closed silently as
//     Superseded on today, and the new schedule starts as if the task had
//     just been created on today (see Create), including when nothing was
//     open (a finished one-off, a series past its end date). The new
//     schedule must pass Create's date rules. A paused task stays paused,
//     with no open occurrence, but its new schedule is checked the same way.
//   - Only the interval or the end date of a repeats-after-completion task
//     changed (same first due date): the first due date is not checked again,
//     so it may be in the past, and the open occurrence is kept, not
//     superseded; the new interval counts from the next completion or
//     discard. A new end date must be today or later ("afterCompletion.end").
//     A kept occurrence dated after the new end date stays until handled, as
//     a calendar occurrence past its end date does. With nothing open (the
//     series had ended), a changed end date (today or later, or none) opens a
//     new occurrence due today; a new interval alone leaves the series ended.
//     A paused task stays paused, with no occurrence. A change of the first
//     due date or of the schedule type is the previous case.
//   - Only the miss policy changed: the occurrence is kept and the new
//     policy applies at once (it is rolled forward under updated), so
//     switching to auto-discard expires an occurrence whose day has passed.
//   - Nothing the engine knows about changed (the title, the notes, the
//     person or the room changed): the occurrence is left alone.
//
// An unchanged schedule is never checked against today again: a task whose
// first due date has passed can still be renamed or change policy.
func Edit(old Task, open *Occurrence, updated Task, today Date) (Result, error) {
	if err := old.Validate(); err != nil {
		return Result{}, err
	}
	if err := updated.Validate(); err != nil {
		return Result{}, err
	}
	if old.Paused != updated.Paused {
		return Result{}, fmt.Errorf("%w: use Pause or Resume to change whether a task is paused", ErrInvalidTransition)
	}
	if old.Paused {
		if open != nil {
			return Result{}, fmt.Errorf("%w: a paused task has no open occurrence", ErrPaused)
		}
		switch {
		case old.Schedule.Equal(updated.Schedule):
		case intervalOrEndOnly(old.Schedule, updated.Schedule):
			if err := checkNewEnd(old.Schedule, updated.Schedule, today); err != nil {
				return Result{}, err
			}
		default:
			if _, err := firstForNew(updated.Schedule, today); err != nil {
				return Result{}, err
			}
		}
		return Result{}, nil
	}

	rolled, err := RollForward(old, open, today)
	if err != nil {
		return Result{}, err
	}
	switch {
	case !old.Schedule.Equal(updated.Schedule) && intervalOrEndOnly(old.Schedule, updated.Schedule):
		if err := checkNewEnd(old.Schedule, updated.Schedule, today); err != nil {
			return Result{}, err
		}
		kept := rolled
		// A series that had ended restarts only if its end date changed (a
		// changed one is today or later, or none: checkNewEnd). A new
		// interval alone leaves it ended.
		if kept.Open == nil && old.Schedule.AfterCompletion.End != updated.Schedule.AfterCompletion.End {
			kept.Open = &Occurrence{Due: today}
		}
		again, err := RollForward(updated, kept.Open, today)
		if err != nil {
			return Result{}, err
		}
		return chain(kept, again), nil
	case !old.Schedule.Equal(updated.Schedule):
		created, err := Create(updated, today)
		if err != nil {
			return Result{}, err
		}
		res := rolled
		if res.Open != nil {
			res.Closed = append(res.Closed, Closed{
				Due: res.Open.Due, State: Superseded, On: today, Existing: len(res.Closed) == 0,
			})
		}
		res.Closed = append(res.Closed, created.Closed...)
		res.Open = created.Open
		return res, nil
	case old.Policy != updated.Policy:
		again, err := RollForward(updated, rolled.Open, today)
		if err != nil {
			return Result{}, err
		}
		return chain(rolled, again), nil
	default:
		return rolled, nil
	}
}

// intervalOrEndOnly reports whether the two schedules are repeats-after-
// completion rules with the same first due date, so that only the interval
// and/or the end date can differ.
func intervalOrEndOnly(old, updated Schedule) bool {
	return old.Kind == AfterCompletionKind && updated.Kind == AfterCompletionKind &&
		old.AfterCompletion.FirstDue == updated.AfterCompletion.FirstDue
}

// checkNewEnd refuses a changed end date that is in the past. An unchanged end
// date is never checked again.
func checkNewEnd(old, updated Schedule, today Date) error {
	if err := validDay("today", today); err != nil {
		return err
	}
	end := updated.AfterCompletion.End
	if end != old.AfterCompletion.End && !end.IsZero() && end.Before(today) {
		return invalid("afterCompletion.end", EndPast)
	}
	return nil
}

// chain joins two consecutive steps, b having been given a's open
// occurrence. An entry of b closes a stored occurrence only if a closed
// nothing, since otherwise a's open occurrence was never stored.
func chain(a, b Result) Result {
	res := Result{Closed: slices.Clone(a.Closed), Open: b.Open}
	for _, cl := range b.Closed {
		cl.Existing = cl.Existing && len(a.Closed) == 0
		res.Closed = append(res.Closed, cl)
	}
	return res
}

// Equal reports whether two schedules describe the same rule. The order of
// chosen weekdays does not matter.
func (s Schedule) Equal(o Schedule) bool {
	if s.Kind != o.Kind || s.OneOff != o.OneOff || s.AfterCompletion != o.AfterCompletion {
		return false
	}
	a, b := s.Calendar, o.Calendar
	if a.Pattern != b.Pattern || a.Every != b.Every || a.Unit != b.Unit || a.DayOfMonth != b.DayOfMonth ||
		a.Ordinal != b.Ordinal || a.From != b.From || a.End != b.End {
		return false
	}
	if (a.Weekday == nil) != (b.Weekday == nil) || (a.Weekday != nil && *a.Weekday != *b.Weekday) {
		return false
	}
	return weekdaySet(a.Weekdays) == weekdaySet(b.Weekdays)
}

// weekdaySet returns the weekdays as a bit set. Out-of-range values, which
// Validate refuses, all map to the empty bit.
func weekdaySet(ws []time.Weekday) uint8 {
	var set uint8
	for _, w := range ws {
		set |= 1 << uint(w)
	}
	return set
}

// nextAfter returns the occurrence that follows one dated prevDue once it is
// closed with how (Done, Discarded or Expired) on day on, or nil when the
// series ends there. The schedule must be valid.
//
//   - One-off: nothing follows.
//   - After completion: one interval after on for Done and Discarded (late
//     or early alike), one interval after prevDue for Expired.
//   - Calendar: the first rule date after prevDue, whatever the action and
//     its day. Completing early therefore leaves the following date in place.
func nextAfter(s Schedule, prevDue Date, how State, on Date) *Occurrence {
	switch s.Kind {
	case OneOffKind:
		return nil
	case CalendarKind:
		return occurrence(s.Calendar.after(prevDue))
	}
	from := prevDue
	if how != Expired {
		from = on
	}
	return occurrence(s.AfterCompletion.next(from))
}

func (a AfterCompletion) next(from Date) (Date, bool) {
	r := a.Interval.add(from, 1)
	if !r.Valid() || (!a.End.IsZero() && r.After(a.End)) {
		return Date{}, false
	}
	return r, true
}

func occurrence(d Date, ok bool) *Occurrence {
	if !ok {
		return nil
	}
	return &Occurrence{Due: d}
}

// RollForward brings a task's open occurrence up to date on today and
// returns what must be recorded. It is idempotent: calling it again with the
// returned open occurrence and the same day returns no changes.
//
// Auto-discard: an occurrence whose date is before today expired at the end
// of its day. The next one follows and expires in turn while it is before
// today. The result's open occurrence is dated today or later, or is nil
// when the series ended.
//
// Stays until handled: only a calendar occurrence changes. When the next
// rule date has arrived (is on or before today) the open occurrence is
// superseded by it, and so on, so the result's open occurrence is the latest
// rule date on or before today. A one-off or after-completion occurrence
// stays open however long ago its date was.
//
// Long gaps (server off for months): the passed-in open occurrence is always
// closed (Existing true). Occurrences that would have been created and closed
// during the gap are returned with Existing false only when their date is
// within RecordWindowDays before today; older ones are treated as never
// created and are not returned. The work done is bounded whatever the gap.
//
// A task without an open occurrence is returned unchanged. A paused task
// has none; passing one gives ErrPaused.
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
// policy.
//
// open is the stored open occurrence and seen the date of the occurrence the
// member acted on, as the screen showed it (the zero Date for an undated
// one-off). Act rolls open forward on today itself: if that would close it
// (an auto-discard occurrence whose day has passed, a calendar occurrence a
// newer one has replaced), or if open is not the occurrence the member saw
// (something else already stored its replacement), the member is acting on
// something that is no longer there, and Act returns ErrStale. The service
// then calls RollForward, stores the result and shows the task again. A nil
// open also gives ErrStale.
//
// The next occurrence is:
//
//   - one-off: none;
//   - after completion: one interval after today, whether that is late or
//     early, done or discarded;
//   - calendar: the first rule date after the one acted on, so completing
//     early leaves the following date in place.
func Act(t Task, open *Occurrence, seen Date, how State, today Date) (Result, error) {
	if err := t.Validate(); err != nil {
		return Result{}, err
	}
	if how != Done && how != Discarded {
		return Result{}, fmt.Errorf("%w: a member can only complete or discard, not %s", ErrInvalidTransition, how)
	}
	if t.Paused {
		return Result{}, ErrPaused
	}
	if open == nil {
		return Result{}, fmt.Errorf("%w: the task has no open occurrence", ErrStale)
	}
	if open.Due != seen {
		return Result{}, fmt.Errorf("%w: the member saw the occurrence of %s, the open one is of %s", ErrStale, seen, open.Due)
	}
	rolled, err := RollForward(t, open, today)
	if err != nil {
		return Result{}, err
	}
	if len(rolled.Closed) > 0 {
		return Result{}, fmt.Errorf("%w: the occurrence of %s was closed as %s", ErrStale, open.Due, rolled.Closed[0].State)
	}
	return Result{
		Closed: []Closed{{Due: open.Due, State: how, On: today, Existing: true}},
		Open:   nextAfter(t.Schedule, open.Due, how, today),
	}, nil
}

// Pause pauses a repeating task on today. The open occurrence is first rolled
// forward, then whatever is still open is closed silently as Discarded on
// today. The result has no open occurrence. A task with nothing open once
// rolled forward has ended (its end date has passed, or its rule has no
// date left): it is not paused (ErrEnded), so that a finished task never
// comes back as a paused one.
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
	rolled, err := RollForward(t, open, today)
	if err != nil {
		return Result{}, err
	}
	if rolled.Open == nil {
		return Result{}, ErrEnded
	}
	return closeRolled(rolled, today), nil
}

// Delete deletes a task of any kind on today, as Pause does for a repeating
// one: the open occurrence is first rolled forward, then whatever is still
// open is closed silently as Discarded on today. The result has no open
// occurrence. A paused task has none to close.
func Delete(t Task, open *Occurrence, today Date) (Result, error) {
	if err := t.Validate(); err != nil {
		return Result{}, err
	}
	if t.Paused {
		if open != nil {
			return Result{}, fmt.Errorf("%w: a paused task has no open occurrence", ErrPaused)
		}
		return Result{}, validDay("today", today)
	}
	return closeSilently(t, open, today)
}

// closeSilently rolls open forward on today, then closes what is still open
// as Discarded on today.
func closeSilently(t Task, open *Occurrence, today Date) (Result, error) {
	res, err := RollForward(t, open, today)
	if err != nil {
		return Result{}, err
	}
	return closeRolled(res, today), nil
}

// closeRolled closes what a roll forward left open as Discarded on today.
func closeRolled(res Result, today Date) Result {
	if res.Open != nil {
		res.Closed = append(res.Closed, Closed{
			Due: res.Open.Due, State: Discarded, On: today, Existing: len(res.Closed) == 0,
		})
		res.Open = nil
	}
	return res
}

// Resume resumes a paused repeating task on today and returns its new open
// occurrence (nil when the end date has passed). t.Paused must be true.
//
//   - Calendar: the first rule date on or after today (and on or after the
//     counted-from date).
//   - After completion: today, even if the first due date has not arrived.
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
		return Result{Open: occurrence(t.Schedule.Calendar.onOrAfter(today))}, nil
	}
	if end := t.Schedule.AfterCompletion.End; !end.IsZero() && today.After(end) {
		return Result{}, nil
	}
	return Result{Open: &Occurrence{Due: today}}, nil
}
