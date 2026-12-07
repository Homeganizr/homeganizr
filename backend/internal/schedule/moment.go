package schedule

import "time"

// The engine decides by whole days; these place a day, or a time within it,
// on the timeline of a time zone. They read no clock: the instant or the
// zone is given. The service uses them to know "today", when the next day
// starts, and the order of a day's tasks.

// DateIn is the date at t in loc.
func DateIn(t time.Time, loc *time.Location) Date {
	t = t.In(loc)
	return Date{Year: t.Year(), Month: t.Month(), Day: t.Day()}
}

// DayStart is the moment day d starts in loc: the first moment whose date
// in loc is d, so that a day turns once. That is its midnight; the earlier
// of its two midnights when the clocks go back over midnight; or, when they
// jump forward over midnight (so that midnight never happens), the moment
// they jump. A day the zone skipped whole starts where the next one does.
func DayStart(d Date, loc *time.Location) time.Time {
	return firstReached(time.Date(d.Year, d.Month, d.Day, 0, 0, 0, 0, time.UTC), loc)
}

// DueMoment is the moment an occurrence dated d, of a task whose time of
// day is at, is due in loc. It orders the tasks of a day; nothing else
// depends on it.
//
//   - With a time, it is the first moment the clock in loc shows that time
//     on d: the time itself; on a day the clocks go back over it, so that it
//     happens twice, its first pass; on a day the clocks jump over it, so
//     that it never happens, the moment they jump (to a later time).
//   - Without one, it is the very end of d: the start of the next day
//     (DayStart), so that a skipped or repeated midnight counts once.
//
// Two times can then share a moment (both skipped by the same jump, or one
// skipped and the one the clocks jump to): the caller decides between them
// by the time as given.
func DueMoment(d Date, at TimeOfDay, loc *time.Location) time.Time {
	if at.IsZero() {
		return DayStart(d.AddDays(1), loc)
	}
	return firstReached(time.Date(d.Year, d.Month, d.Day, at.Hour(), at.Minute(), 0, 0, time.UTC), loc)
}

// firstReached is the first moment at which the wall clock in loc shows
// target or later, having shown an earlier time just before. target is a
// wall-clock reading written as a time in UTC.
//
// It walks the zone's periods (each with one offset from UTC) across a
// window around target, considering each period's reading of target and its
// start (where the clocks may have jumped over target), and keeps the
// earliest candidate that reaches target: whatever Go reports about a
// period, only real crossings are kept. Go computes the periods after the tz
// data's last transition from the zone's rule, and there it can report a
// period ending at the very instant asked about: the walk then steps a
// minute on, so it always moves forward. It takes at most momentSteps
// steps; past that it searches the window minute by minute instead
// (scanReached). That search is not an exception: with Go's embedded tz
// data, in every zone with daylight saving (Paris, Cairo, ...), the days
// around each leap-year turn from 2028-12-30 on (2028-12-30 to 2029-01-02,
// 2032-12-30 to 2033-01-02, ...) report such a period for longer than the
// walk's steps, and always fall back to it. It costs a few thousand cheap
// steps; do not drop it as dead code.
func firstReached(target time.Time, loc *time.Location) time.Time {
	lo, hi := target.Add(-momentWindow), target.Add(momentWindow)
	var first time.Time
	consider := func(t time.Time) {
		if !reaches(t, target, loc) || (!first.IsZero() && !t.Before(first)) {
			return
		}
		first = t
	}
	x, walked := lo, false
	for range momentSteps {
		local := x.In(loc)
		start, end := local.ZoneBounds()
		_, offset := local.Zone()
		consider(target.Add(-time.Duration(offset) * time.Second)) // target on this period's clock
		if !start.IsZero() {
			consider(start) // the clocks may have jumped over target
		}
		if end.IsZero() || !end.Before(hi) {
			walked = true
			break
		}
		if end.After(x) {
			x = end
		} else {
			x = x.Add(time.Minute) // a period reported as ending where it was asked about
		}
	}
	if !walked {
		first = scanReached(target, loc, lo, hi)
	}
	if first.IsZero() {
		// Not reached within a day either side: no zone is that far from
		// UTC, so this is a broken zone. Go's own reading of the wall clock.
		return time.Date(target.Year(), target.Month(), target.Day(), target.Hour(), target.Minute(), 0, 0, loc)
	}
	return first
}

// wallClock is what the clock in loc shows at t, written as a time in UTC
// so that two readings compare as wall-clock times.
func wallClock(t time.Time, loc *time.Location) time.Time {
	l := t.In(loc)
	return time.Date(l.Year(), l.Month(), l.Day(), l.Hour(), l.Minute(), l.Second(), l.Nanosecond(), time.UTC)
}

// reaches reports whether the clock in loc reaches target at t: it shows
// target or later at t, and an earlier time just before.
func reaches(t, target time.Time, loc *time.Location) bool {
	return !wallClock(t, loc).Before(target) && wallClock(t.Add(-time.Nanosecond), loc).Before(target)
}

// scanReached finds the first moment between lo and hi at which the clock
// in loc shows target or later, a minute at a time, then to the nanosecond
// within the minute; zero when it never does.
func scanReached(target time.Time, loc *time.Location, lo, hi time.Time) time.Time {
	for t := lo; t.Before(hi); t = t.Add(time.Minute) {
		if wallClock(t, loc).Before(target) {
			continue
		}
		// target is reached within the minute before t: narrow it down.
		before, after := t.Add(-time.Minute), t
		for after.Sub(before) > time.Nanosecond {
			mid := before.Add(after.Sub(before) / 2)
			if wallClock(mid, loc).Before(target) {
				before = mid
			} else {
				after = mid
			}
		}
		return after
	}
	return time.Time{}
}

const (
	// momentWindow bounds, either side of target read in UTC, where
	// firstReached looks for it: every offset in the tz database is well
	// within a day of UTC.
	momentWindow = 30 * time.Hour
	// momentSteps bounds firstReached's walk over the zone's periods: a
	// window holds a handful of periods.
	momentSteps = 256
)
