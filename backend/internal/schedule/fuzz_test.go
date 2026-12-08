package schedule

import (
	"math/rand/v2"
	"slices"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	"golang.org/x/text/language"
)

// fuzzCase holds raw inputs from which a task, an open occurrence and a day
// are built.
type fuzzCase struct {
	kind, pattern, unit, every   uint8
	dom, ordinal, weekdays, wd   uint8
	policy                       uint8
	from, end, open, today, span uint16
}

// schedule builds the case's schedule counted from (or first due on) from.
func (f fuzzCase) schedule(from Date) Schedule {
	every := 1 + int(f.every)%30
	end := Date{}
	if f.end%3 == 0 {
		end = from.AddDays(int(f.end) % 5000)
	}
	switch f.kind % 3 {
	case 0:
		mode := OneOffMode(1 + f.pattern%3)
		d := Date{}
		if mode != NoDate {
			d = from
		}
		return Schedule{Kind: OneOffKind, OneOff: OneOff{Mode: mode, Date: d}}
	case 1:
		return Schedule{Kind: AfterCompletionKind, AfterCompletion: AfterCompletion{
			Interval: Interval{Every: every, Unit: Unit(1 + f.unit%4)}, FirstDue: from, End: end,
		}}
	default:
		c := Calendar{Pattern: Pattern(1 + f.pattern%4), Every: every, From: from, End: end}
		switch c.Pattern {
		case EveryInterval:
			c.Unit = Unit(1 + f.unit%4)
		case ChosenWeekdays:
			mask := f.weekdays%127 + 1
			for w := range 7 {
				if mask&(1<<w) != 0 {
					c.Weekdays = append(c.Weekdays, time.Weekday(w))
				}
			}
		case DayOfMonth:
			c.DayOfMonth = 1 + int(f.dom)%31
		case NthWeekday:
			c.Ordinal = []int{1, 2, 3, 4, Last}[f.ordinal%5]
			c.Weekday = ptr(time.Weekday(f.wd % 7))
		}
		return Schedule{Kind: CalendarKind, Calendar: c}
	}
}

func (f fuzzCase) build() (Task, *Occurrence, Date) {
	base := day("2000-01-01")
	from := base.AddDays(int(f.from) % 20000)
	today := base.AddDays(int(f.today) % 22000)
	s := f.schedule(from)
	t := Task{Schedule: s, Policy: MissPolicy(1 + f.policy%2)}

	// The open occurrence: the first one, or a rule-consistent later one.
	open := first(s, from)
	if open != nil && s.Kind == CalendarKind {
		if d, ok := s.Calendar.onOrAfter(from.AddDays(int(f.open) % 8000)); ok {
			open = &Occurrence{Due: d}
		}
	}
	return t, open, today
}

func checkInvariants(t *testing.T, f fuzzCase) {
	t.Helper()
	tk, open, today := f.build()
	require.NoError(t, tk.Validate())

	// Roll forward twice equals once.
	once, err := RollForward(tk, open, today)
	require.NoError(t, err)
	twice, err := RollForward(tk, once.Open, today)
	require.NoError(t, err)
	require.Empty(t, twice.Closed, "second roll forward must not close anything")
	require.Equal(t, once.Open, twice.Open)

	// What is closed is in date order; only the first was stored before.
	for i, c := range once.Closed {
		require.Equal(t, i == 0, c.Existing)
		if i > 0 {
			require.True(t, c.Due.After(once.Closed[i-1].Due), "closed in date order")
		}
		switch c.State {
		case Expired:
			require.True(t, c.Due.Before(today))
			require.Equal(t, c.Due, c.On)
		case Superseded:
			require.True(t, c.On.After(c.Due))
			require.False(t, c.On.After(today))
		default:
			t.Fatalf("roll forward produced %s", c.State)
		}
		if i > 0 {
			require.False(t, c.Due.Before(today.AddDays(-RecordWindowDays)), "intermediate within the window")
		}
	}
	if len(once.Closed) > 0 && once.Open != nil {
		require.True(t, once.Open.Due.After(once.Closed[len(once.Closed)-1].Due))
	}
	if once.Open != nil && tk.Policy == AutoDiscard && !once.Open.Due.IsZero() {
		require.False(t, once.Open.Due.Before(today), "auto-discard leaves nothing past open")
	}
	if once.Open != nil && tk.Schedule.Kind == CalendarKind {
		require.True(t, matches(tk.Schedule.Calendar, once.Open.Due), "open is a rule date")
	}
	if open != nil && tk.Policy == StaysUntilHandled {
		require.NotNil(t, once.Open, "stays until handled keeps something on the list however long the absence")
	}

	// Act refuses exactly the occurrences that rolling forward closes.
	_, err = Act(tk, open, seenOf(open), Done, today)
	if open == nil || len(once.Closed) > 0 {
		require.ErrorIs(t, err, ErrStale)
	} else {
		require.NoError(t, err)
	}

	// The next occurrence is strictly after the previous date (and after
	// the action day).
	if once.Open != nil && tk.Schedule.Kind.Repeating() {
		prev := once.Open.Due
		for _, how := range []State{Done, Discarded, Expired} {
			next := nextAfter(tk.Schedule, prev, how, today)
			if next == nil {
				continue
			}
			// After completion done or discarded counts from the action
			// day, so a very early completion can land before prev.
			after := prev
			if tk.Schedule.Kind == AfterCompletionKind && how != Expired {
				after = today
			}
			require.True(t, next.Due.After(after), "%s: next %s after %s", how, next.Due, after)
		}
		res, err := Act(tk, once.Open, once.Open.Due, Done, today)
		require.NoError(t, err)
		require.Len(t, res.Closed, 1)
		if res.Open != nil {
			if tk.Schedule.Kind == CalendarKind {
				require.True(t, res.Open.Due.After(prev))
			} else {
				require.True(t, res.Open.Due.After(today))
			}
		}
		again, err := RollForward(tk, res.Open, today)
		require.NoError(t, err)
		require.Empty(t, again.Closed, "Act leaves a rolled-forward state")
	}

	// Projections are sorted, unique and within the window.
	to := today.AddDays(int(f.span) % 800)
	proj, err := Project(tk, once.Open, today, to, 0)
	require.NoError(t, err)
	for i, d := range proj {
		require.False(t, d.Before(today))
		require.False(t, d.After(to))
		if i > 0 {
			require.True(t, d.After(proj[i-1]), "sorted and unique")
		}
		if tk.Schedule.Kind == CalendarKind {
			require.True(t, matches(tk.Schedule.Calendar, d))
		}
	}
	limited, err := Project(tk, once.Open, today, to, 3)
	require.NoError(t, err)
	require.Equal(t, proj[:min(3, len(proj))], limited)

	checkCreate(t, tk, today)
	checkEdit(t, f, tk, open, today, once)

	// A task with nothing open once brought up to date has ended and is not
	// paused; pausing then resuming any other leaves a consistent state.
	if tk.Schedule.Kind.Repeating() && once.Open == nil {
		_, err := Pause(tk, open, today)
		require.ErrorIs(t, err, ErrEnded)
	} else if tk.Schedule.Kind.Repeating() {
		p, err := Pause(tk, open, today)
		require.NoError(t, err)
		require.Nil(t, p.Open)
		tk.Paused = true
		r, err := Resume(tk, today)
		require.NoError(t, err)
		if r.Open != nil {
			require.False(t, r.Open.Due.Before(today))
		}
	}

	_, err = Describe(tk.Schedule, language.English)
	require.NoError(t, err)
}

// checkCreate checks Create and Preview for the task created on today.
func checkCreate(t *testing.T, tk Task, today Date) {
	t.Helper()
	created, err := Create(tk, today)
	prev, prevErr := Preview(tk, today, 5)
	require.Equal(t, err, prevErr, "Preview refuses exactly what Create refuses")
	if err != nil {
		var ve *ValidationError
		require.ErrorAs(t, err, &ve)
		s := tk.Schedule
		switch ve.Field {
		case "oneOff.date":
			require.True(t, s.OneOff.Date.Before(today))
		case "afterCompletion.firstDue":
			require.True(t, s.AfterCompletion.FirstDue.Before(today))
		case "calendar.end":
			require.Nil(t, first(s, today))
		default:
			t.Fatalf("unexpected creation error %v", err)
		}
		return
	}
	require.Empty(t, created.Closed)
	require.NotNil(t, created.Open)
	again, err := RollForward(tk, created.Open, today)
	require.NoError(t, err)
	require.Empty(t, again.Closed, "a new task needs no roll forward")

	if created.Open.Due.IsZero() {
		require.Empty(t, prev)
		return
	}
	require.False(t, created.Open.Due.Before(today), "no dates in the past when creating")
	require.Equal(t, created.Open.Due, prev[0], "Preview starts with the date the task will really be due")
	require.True(t, slices.IsSortedFunc(prev, Date.Compare))
	for i, d := range prev[1:] {
		require.True(t, d.After(prev[i]))
	}
	if tk.Schedule.Kind == CalendarKind {
		proj, err := Project(tk, created.Open, today, Date{Year: maxYear, Month: time.December, Day: 31}, 5)
		require.NoError(t, err)
		require.Equal(t, proj, prev, "Preview of a calendar task equals its projection once created")
	}
}

// checkEdit checks Edit for an unchanged task, a policy change and a
// schedule change.
func checkEdit(t *testing.T, f fuzzCase, tk Task, open *Occurrence, today Date, rolled Result) {
	t.Helper()
	same, err := Edit(tk, open, tk, today)
	require.NoError(t, err)
	require.Equal(t, rolled, same, "editing anything else leaves the occurrence alone")

	other := tk
	other.Policy = AutoDiscard + StaysUntilHandled - tk.Policy
	pol, err := Edit(tk, open, other, today)
	require.NoError(t, err)
	again, err := RollForward(other, pol.Open, today)
	require.NoError(t, err)
	require.Empty(t, again.Closed, "the new policy applies at once")
	require.GreaterOrEqual(t, len(pol.Closed), len(rolled.Closed))
	for i, c := range rolled.Closed {
		require.Equal(t, c, pol.Closed[i], "history under the old policy comes first")
	}
	for i, c := range pol.Closed {
		require.Equal(t, i == 0, c.Existing)
	}

	updated := tk
	updated.Schedule = f.schedule(today.AddDays(int(f.span) % 50))
	if updated.Schedule.Equal(tk.Schedule) {
		return
	}
	edited, err := Edit(tk, open, updated, today)
	created, createErr := Create(updated, today)
	if createErr != nil {
		require.Equal(t, createErr, err, "a schedule change follows the creation rules")
		return
	}
	require.NoError(t, err)
	require.Equal(t, created.Open, edited.Open, "the new schedule starts as if just created")
	want := slices.Clone(rolled.Closed)
	if rolled.Open != nil {
		want = append(want, Closed{Due: rolled.Open.Due, State: Superseded, On: today, Existing: len(rolled.Closed) == 0})
	}
	require.Equal(t, want, edited.Closed)
}

func randomFuzzCase(r *rand.Rand) fuzzCase {
	u8 := func() uint8 { return uint8(r.UintN(256)) }
	u16 := func() uint16 { return uint16(r.UintN(65536)) }
	return fuzzCase{u8(), u8(), u8(), u8(), u8(), u8(), u8(), u8(), u8(), u16(), u16(), u16(), u16(), u16()}
}

func TestInvariantsRandom(t *testing.T) {
	r := rand.New(rand.NewPCG(7, 11))
	n := 5000
	if testing.Short() {
		n = 500
	}
	for range n {
		checkInvariants(t, randomFuzzCase(r))
	}
}

func FuzzEngine(f *testing.F) {
	r := rand.New(rand.NewPCG(3, 5))
	for range 20 {
		c := randomFuzzCase(r)
		f.Add(c.kind, c.pattern, c.unit, c.every, c.dom, c.ordinal, c.weekdays, c.wd, c.policy, c.from, c.end, c.open, c.today, c.span)
	}
	f.Fuzz(func(t *testing.T, kind, pattern, unit, every, dom, ordinal, weekdays, wd, policy uint8, from, end, open, today, span uint16) {
		checkInvariants(t, fuzzCase{kind, pattern, unit, every, dom, ordinal, weekdays, wd, policy, from, end, open, today, span})
	})
}
