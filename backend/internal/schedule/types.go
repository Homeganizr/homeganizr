package schedule

import (
	"errors"
	"fmt"
	"time"
)

// Errors returned by the engine. Validation failures are *ValidationError
// values that match ErrInvalid with errors.Is.
var (
	ErrInvalid      = errors.New("invalid schedule")
	ErrNotRepeating = errors.New("only repeating tasks can be paused or resumed")
	ErrPaused       = errors.New("task is paused")
	ErrNotPaused    = errors.New("task is not paused")
	// ErrEnded: the repeating task has nothing open once it is brought up
	// to date (its end date has passed, or its rule has no date left), so
	// there is nothing to pause.
	ErrEnded             = errors.New("task has ended")
	ErrInvalidTransition = errors.New("invalid occurrence transition")
	// ErrStale: the occurrence given is no longer the task's open one (it
	// has expired or been superseded since it was read). Roll forward,
	// store the result and read the task again.
	ErrStale = errors.New("occurrence is no longer the open one")
)

// MaxEvery is the largest accepted "every N" count.
const MaxEvery = 999

// RecordWindowDays bounds how far back RollForward records occurrences that
// never existed in storage. See RollForward.
const RecordWindowDays = 366

// ValidationError describes one invalid field. It matches ErrInvalid.
// Reason says what is wrong, as a stable identifier; Message says it to a
// person, in their language (see invalid.go).
type ValidationError struct {
	Field  string // path of the field, such as "calendar.dayOfMonth"
	Reason Reason
	// Max is the largest value allowed, set for EveryOutOfRange.
	Max int
	// Start is the date the end date must not precede, set for
	// EndBeforeStart.
	Start Date
}

// Error names the field and the reason, and nothing a person typed.
func (e *ValidationError) Error() string {
	return "invalid schedule: " + e.Field + ": " + string(e.Reason)
}

// Is makes errors.Is(err, ErrInvalid) true.
func (e *ValidationError) Is(target error) bool { return target == ErrInvalid }

func invalid(field string, r Reason) error {
	return &ValidationError{Field: field, Reason: r}
}

// Unit is the unit of an interval.
type Unit int

// Interval units. The zero value is invalid.
const (
	Days Unit = iota + 1
	Weeks
	Months
	Years
)

func (u Unit) String() string {
	switch u {
	case Days:
		return "day"
	case Weeks:
		return "week"
	case Months:
		return "month"
	case Years:
		return "year"
	default:
		return fmt.Sprintf("Unit(%d)", int(u))
	}
}

func (u Unit) valid() bool { return u >= Days && u <= Years }

// Interval is "every N units".
type Interval struct {
	Every int
	Unit  Unit
}

func (iv Interval) validate(field string) error {
	if !iv.Unit.valid() {
		return invalid(field+".unit", UnitUnknown)
	}
	if iv.Every < 1 || iv.Every > MaxEvery {
		return &ValidationError{Field: field + ".every", Reason: EveryOutOfRange, Max: MaxEvery}
	}
	return nil
}

// add returns d plus the interval, counted from d. Month and year steps
// fall back to the last day of a shorter month.
func (iv Interval) add(d Date, times int) Date {
	switch iv.Unit {
	case Days:
		return d.AddDays(iv.Every * times)
	case Weeks:
		return d.AddDays(7 * iv.Every * times)
	case Months:
		return d.AddMonths(iv.Every * times)
	default:
		return d.AddMonths(12 * iv.Every * times)
	}
}

// fixedDays returns the length of the interval in days for days and weeks,
// and 0 for months and years.
func (iv Interval) fixedDays() int {
	switch iv.Unit {
	case Days:
		return iv.Every
	case Weeks:
		return 7 * iv.Every
	default:
		return 0
	}
}

// Kind is the type of schedule.
type Kind int

// Schedule kinds. The zero value is invalid.
const (
	OneOffKind Kind = iota + 1
	AfterCompletionKind
	CalendarKind
)

func (k Kind) String() string {
	switch k {
	case OneOffKind:
		return "one_off"
	case AfterCompletionKind:
		return "after_completion"
	case CalendarKind:
		return "calendar"
	default:
		return fmt.Sprintf("Kind(%d)", int(k))
	}
}

// Repeating reports whether the kind repeats.
func (k Kind) Repeating() bool { return k == AfterCompletionKind || k == CalendarKind }

// OneOffMode says how a one-off task is dated.
type OneOffMode int

// One-off modes. The zero value is invalid.
const (
	ScheduledDay OneOffMode = iota + 1 // "do this on 14 March"
	Deadline                           // "do this by 14 March"
	NoDate                             // to be done whenever
)

func (m OneOffMode) String() string {
	switch m {
	case ScheduledDay:
		return "scheduled_day"
	case Deadline:
		return "deadline"
	case NoDate:
		return "no_date"
	default:
		return fmt.Sprintf("OneOffMode(%d)", int(m))
	}
}

// OneOff happens once. Date is required for ScheduledDay and Deadline and
// must be zero for NoDate.
type OneOff struct {
	Mode OneOffMode
	Date Date
}

// AfterCompletion repeats one interval after the day the previous
// occurrence was completed or discarded by hand, or after its date when it
// expired.
type AfterCompletion struct {
	Interval Interval
	FirstDue Date
	End      Date // optional, inclusive; zero means no end
	// LastDone is a new-task input, resolved to FirstDue before validation.
	LastDone Date
}

// Pattern is the shape of a calendar rule.
type Pattern int

// Calendar patterns. The zero value is invalid.
const (
	// EveryInterval: every N days, weeks, months or years from From.
	EveryInterval Pattern = iota + 1
	// ChosenWeekdays: the chosen weekdays, every N weeks. Weeks run Monday
	// to Sunday; the week containing From is week 0.
	ChosenWeekdays
	// DayOfMonth: a day of the month, every N months; the last day of the
	// month when the month is shorter. The month of From is month 0.
	DayOfMonth
	// NthWeekday: the first to fourth, or last, weekday of the month, every
	// N months. The month of From is month 0.
	NthWeekday
)

func (p Pattern) String() string {
	switch p {
	case EveryInterval:
		return "interval"
	case ChosenWeekdays:
		return "weekdays"
	case DayOfMonth:
		return "day_of_month"
	case NthWeekday:
		return "nth_weekday"
	default:
		return fmt.Sprintf("Pattern(%d)", int(p))
	}
}

// Last is the Ordinal for "the last weekday of the month".
const Last = -1

// Calendar is a rule fixed to the calendar. Every is the N of "every N":
// in Unit for EveryInterval, in weeks for ChosenWeekdays, in months for
// DayOfMonth and NthWeekday. Fields that do not belong to Pattern must be
// left at their zero value (nil for Weekday); Validate rejects them
// otherwise.
type Calendar struct {
	Pattern    Pattern
	Every      int
	Unit       Unit           // EveryInterval only
	Weekdays   []time.Weekday // ChosenWeekdays only; at least one, no repeats
	DayOfMonth int            // DayOfMonth only; 1 to 31
	Ordinal    int            // NthWeekday only; 1 to 4, or Last
	// Weekday is required for NthWeekday and must be nil otherwise. It is a
	// pointer because the zero time.Weekday is Sunday, so "unset" could not
	// be told apart from a stray Sunday.
	Weekday *time.Weekday
	From    Date // the counted-from date; required
	End     Date // optional, inclusive; zero means no end
}

// Schedule is a task's schedule. Exactly the member matching Kind is used;
// the others must be left zero.
type Schedule struct {
	Kind            Kind
	OneOff          OneOff
	AfterCompletion AfterCompletion
	Calendar        Calendar
}

// MissPolicy decides what happens when an occurrence's date passes.
type MissPolicy int

// Miss policies. The zero value is invalid.
const (
	// AutoDiscard: the occurrence expires on its own at the end of its day.
	AutoDiscard MissPolicy = iota + 1
	// StaysUntilHandled: the occurrence stays until a member completes or
	// discards it (a calendar occurrence is superseded by the next one).
	StaysUntilHandled
)

func (p MissPolicy) String() string {
	switch p {
	case AutoDiscard:
		return "auto_discard"
	case StaysUntilHandled:
		return "stays_until_handled"
	default:
		return fmt.Sprintf("MissPolicy(%d)", int(p))
	}
}

// DefaultMissPolicy returns the policy a new task gets: auto-discard for
// calendar tasks, stays until handled for every other kind.
func DefaultMissPolicy(k Kind) MissPolicy {
	if k == CalendarKind {
		return AutoDiscard
	}
	return StaysUntilHandled
}

// State is the state of an occurrence.
type State int

// Occurrence states. The zero value is invalid.
const (
	Open       State = iota + 1 // set on creation
	Done                        // completed by a member
	Discarded                   // discarded by a member (also used when pausing)
	Expired                     // auto-discarded at the end of its day
	Superseded                  // replaced by a newer calendar occurrence, or closed by a schedule edit
)

func (s State) String() string {
	switch s {
	case Open:
		return "open"
	case Done:
		return "done"
	case Discarded:
		return "discarded"
	case Expired:
		return "expired"
	case Superseded:
		return "superseded"
	default:
		return fmt.Sprintf("State(%d)", int(s))
	}
}

// Visible reports whether the UI (and the agent) may ever show an
// occurrence in this state. Only open and done are visible.
func (s State) Visible() bool { return s == Open || s == Done }

// Task is what the engine needs to know about a task.
type Task struct {
	Schedule Schedule
	Policy   MissPolicy
	Paused   bool
}

// Occurrence is a task's open occurrence. A zero Due means undated (a
// one-off with no date). A task has at most one open occurrence; an active
// repeating task always has exactly one, possibly dated in the future.
type Occurrence struct {
	Due Date
}

// Closed is a state change to record in storage.
type Closed struct {
	Due   Date  // the occurrence's date (zero for an undated one-off)
	State State // Done, Discarded, Expired or Superseded
	// On is the day the change took effect: the action day for Done and
	// Discarded, the occurrence's own date for Expired (it expired at the
	// end of that day), and for Superseded either the date of the replacing
	// occurrence (it was replaced at the start of that day) or the day of
	// the schedule edit that closed it.
	On Date
	// Existing is true when this closes the open occurrence passed in, which
	// is already stored and must be updated. False means the occurrence was
	// never stored and must be inserted directly in its closed state. Create
	// never returns an Existing entry.
	Existing bool
}

// Result is the outcome of an engine step: what to record, in order, and
// the task's open occurrence afterwards (nil when it has none: a finished
// one-off, a series past its end date, or a paused task).
type Result struct {
	Closed []Closed
	Open   *Occurrence
}

// Validate checks the schedule.
func (s Schedule) Validate() error {
	switch s.Kind {
	case OneOffKind:
		if s.AfterCompletion != (AfterCompletion{}) || !s.Calendar.isZero() {
			return invalid("kind", KindMixed)
		}
		return s.OneOff.validate()
	case AfterCompletionKind:
		if s.OneOff != (OneOff{}) || !s.Calendar.isZero() {
			return invalid("kind", KindMixed)
		}
		return s.AfterCompletion.validate()
	case CalendarKind:
		if s.OneOff != (OneOff{}) || s.AfterCompletion != (AfterCompletion{}) {
			return invalid("kind", KindMixed)
		}
		return s.Calendar.validate()
	default:
		return invalid("kind", KindUnknown)
	}
}

func (o OneOff) validate() error {
	switch o.Mode {
	case ScheduledDay, Deadline:
		if o.Date.IsZero() {
			return invalid("oneOff.date", OneOffDateRequired)
		}
		if !o.Date.Valid() {
			return invalid("oneOff.date", OneOffDateInvalid)
		}
	case NoDate:
		if !o.Date.IsZero() {
			return invalid("oneOff.date", OneOffDateUnexpected)
		}
	default:
		return invalid("oneOff.mode", OneOffModeUnknown)
	}
	return nil
}

func (a AfterCompletion) validate() error {
	if !a.LastDone.IsZero() {
		return invalid("afterCompletion.lastDone", LastDoneNewTaskOnly)
	}
	if err := a.Interval.validate("afterCompletion.interval"); err != nil {
		return err
	}
	if a.FirstDue.IsZero() {
		return invalid("afterCompletion.firstDue", FirstDueRequired)
	}
	if !a.FirstDue.Valid() {
		return invalid("afterCompletion.firstDue", FirstDueInvalid)
	}
	return validateEnd("afterCompletion.end", a.End, a.FirstDue)
}

func validateEnd(field string, end, start Date) error {
	if end.IsZero() {
		return nil
	}
	if !end.Valid() {
		return invalid(field, EndInvalid)
	}
	if end.Before(start) {
		return &ValidationError{Field: field, Reason: EndBeforeStart, Start: start}
	}
	return nil
}

func (c Calendar) isZero() bool {
	return c.Pattern == 0 && c.Every == 0 && c.Unit == 0 && len(c.Weekdays) == 0 &&
		c.DayOfMonth == 0 && c.Ordinal == 0 && c.Weekday == nil && c.From.IsZero() && c.End.IsZero()
}

func (c Calendar) validate() error {
	if c.Pattern < EveryInterval || c.Pattern > NthWeekday {
		return invalid("calendar.pattern", PatternUnknown)
	}
	if c.Every < 1 || c.Every > MaxEvery {
		return &ValidationError{Field: "calendar.every", Reason: EveryOutOfRange, Max: MaxEvery}
	}
	if c.From.IsZero() {
		return invalid("calendar.from", FromRequired)
	}
	if !c.From.Valid() {
		return invalid("calendar.from", FromInvalid)
	}
	if err := validateEnd("calendar.end", c.End, c.From); err != nil {
		return err
	}
	if c.Pattern != EveryInterval && c.Unit != 0 {
		return invalid("calendar.unit", FieldUnexpected)
	}
	if c.Pattern != ChosenWeekdays && len(c.Weekdays) != 0 {
		return invalid("calendar.weekdays", FieldUnexpected)
	}
	if c.Pattern != DayOfMonth && c.DayOfMonth != 0 {
		return invalid("calendar.dayOfMonth", FieldUnexpected)
	}
	if c.Pattern != NthWeekday && c.Ordinal != 0 {
		return invalid("calendar.ordinal", FieldUnexpected)
	}
	if c.Pattern != NthWeekday && c.Weekday != nil {
		return invalid("calendar.weekday", FieldUnexpected)
	}
	switch c.Pattern {
	case EveryInterval:
		if !c.Unit.valid() {
			return invalid("calendar.unit", UnitUnknown)
		}
	case ChosenWeekdays:
		if len(c.Weekdays) == 0 {
			return invalid("calendar.weekdays", WeekdaysEmpty)
		}
		var seen [7]bool
		for _, w := range c.Weekdays {
			if w < time.Sunday || w > time.Saturday {
				return invalid("calendar.weekdays", WeekdayUnknown)
			}
			if seen[w] {
				return invalid("calendar.weekdays", WeekdayRepeated)
			}
			seen[w] = true
		}
	case DayOfMonth:
		if c.DayOfMonth < 1 || c.DayOfMonth > 31 {
			return invalid("calendar.dayOfMonth", DayOfMonthOutOfRange)
		}
	case NthWeekday:
		if (c.Ordinal < 1 || c.Ordinal > 4) && c.Ordinal != Last {
			return invalid("calendar.ordinal", OrdinalUnknown)
		}
		if c.Weekday == nil {
			return invalid("calendar.weekday", WeekdayRequired)
		}
		if *c.Weekday < time.Sunday || *c.Weekday > time.Saturday {
			return invalid("calendar.weekday", WeekdayUnknown)
		}
	}
	return nil
}

// Validate checks the task.
func (t Task) Validate() error {
	if err := t.Schedule.Validate(); err != nil {
		return err
	}
	if t.Policy != AutoDiscard && t.Policy != StaysUntilHandled {
		return invalid("policy", PolicyUnknown)
	}
	if t.Paused && !t.Schedule.Kind.Repeating() {
		return invalid("paused", PausedNotRepeating)
	}
	return nil
}

func validDay(field string, d Date) error {
	if !d.Valid() {
		return fmt.Errorf("%w: %s %q", ErrInvalidDate, field, d)
	}
	return nil
}
