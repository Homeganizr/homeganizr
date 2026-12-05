package schedule

import (
	"math/rand/v2"
	"slices"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

// fuzzCase holds raw inputs from which a task, an open occurrence and a day
// are built.
type fuzzCase struct {
	kind, pattern, unit, every   uint8
	dom, ordinal, weekdays, wd   uint8
	policy                       uint8
	from, end, open, today, span uint16
}

func (f fuzzCase) build() (Task, *Occurrence, Date) {
	base := day("2000-01-01")
	from := base.AddDays(int(f.from) % 20000)
	today := base.AddDays(int(f.today) % 22000)
	var s Schedule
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
		s = Schedule{Kind: OneOffKind, OneOff: OneOff{Mode: mode, Date: d}}
	case 1:
		s = Schedule{Kind: AfterCompletionKind, AfterCompletion: AfterCompletion{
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
			c.Ordinal = []int{1, 2, 3, 4, 5, Last}[f.ordinal%6]
			c.Weekday = time.Weekday(f.wd % 7)
		}
		s = Schedule{Kind: CalendarKind, Calendar: c}
	}
	t := Task{Schedule: s, Policy: MissPolicy(1 + f.policy%2)}

	// The open occurrence: the first one, or a rule-consistent later one.
	first, _ := First(s, from)
	open := first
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

	// Next is strictly after the previous date (and after the action day).
	if once.Open != nil && tk.Schedule.Kind.Repeating() {
		prev := once.Open.Due
		for _, how := range []State{Done, Discarded, Expired} {
			next, err := Next(tk.Schedule, prev, how, today)
			require.NoError(t, err)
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
		res, err := Act(tk, *once.Open, Done, today)
		require.NoError(t, err)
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

	// Previews are sorted and not before today (dated one-offs excepted).
	prev, err := Preview(tk.Schedule, today, 5)
	require.NoError(t, err)
	require.LessOrEqual(t, len(prev), 5)
	require.True(t, slices.IsSortedFunc(prev, Date.Compare))
	if tk.Schedule.Kind != OneOffKind {
		for i, d := range prev {
			require.False(t, d.Before(today))
			if i > 0 {
				require.True(t, d.After(prev[i-1]))
			}
		}
	}

	// Pausing then resuming leaves a consistent state.
	if tk.Schedule.Kind.Repeating() {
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

	_, err = Describe(tk.Schedule)
	require.NoError(t, err)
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
