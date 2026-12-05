package schedule

// The probes from the backend review of the scheduling engine, kept as tests.
// The four that failed are adapted to the API that fixes them.

import (
	"math/rand/v2"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Finding 1. Spec: "Nth weekday. The choices are first, second, third,
// fourth and last. There is no fifth."
func TestReviewOrdinalFiveRejected(t *testing.T) {
	err := calNth(5, time.Friday, 1, "2026-12-01").Validate()
	require.ErrorIs(t, err, ErrInvalid, "a fifth weekday is not one of the choices in product.md")
	var ve *ValidationError
	require.ErrorAs(t, err, &ve)
	assert.Equal(t, "calendar.ordinal", ve.Field)
}

// Finding 2. Acting on an occurrence that has already expired is refused.
func TestReviewActOnStaleAutoDiscard(t *testing.T) {
	tk := task(calInterval(1, Weeks, "2026-12-02"), AutoDiscard)
	_, err := Act(tk, occ("2026-12-02"), day("2026-12-02"), Done, day("2026-12-20"))
	require.ErrorIs(t, err, ErrStale, "acting on an occurrence that has already expired should be refused")
}

// Finding 2. Stays until handled, calendar, the next date has arrived: the
// older occurrence is no longer the open one, so nothing is recorded.
func TestReviewActOnStaleStaysCalendar(t *testing.T) {
	tk := task(calInterval(1, Weeks, "2026-12-02"), StaysUntilHandled)
	res, err := Act(tk, occ("2026-12-02"), day("2026-12-02"), Done, day("2026-12-10"))
	require.ErrorIs(t, err, ErrStale)
	assert.Empty(t, res.Closed)
}

// Finding 3. The preview's first date is the date the task will really be
// due. The probe's scenario (a first due date in the past) is now refused
// at creation, and the preview refuses it the same way.
func TestReviewPreviewPastFirstDueStays(t *testing.T) {
	tk := task(afterDone(1, Months, "2026-11-01"), StaysUntilHandled)
	today := day("2026-12-05")
	_, createErr := Create(tk, today)
	require.ErrorIs(t, createErr, ErrInvalid)
	_, err := Preview(tk, today, 3)
	require.Equal(t, createErr, err)

	tk = task(afterDone(1, Months, "2026-12-05"), StaysUntilHandled)
	created, err := Create(tk, today)
	require.NoError(t, err)
	rolled, err := RollForward(tk, created.Open, today)
	require.NoError(t, err)
	prev, err := Preview(tk, today, 3)
	require.NoError(t, err)
	require.Equal(t, rolled.Open.Due, prev[0], "preview's first date should be the date the task is actually due")
	assert.Equal(t, days("2026-12-05", "2027-01-05", "2027-02-05"), prev)
}

// Finding 4. Creating never asks for an update of a row that does not
// exist. The probe's scenarios (past dates with auto-discard) are refused.
func TestReviewCreateAfterCompletionPastAutoDiscard(t *testing.T) {
	today := day("2026-12-05")
	_, err := Create(task(afterDone(1, Weeks, "2026-10-01"), AutoDiscard), today)
	require.ErrorIs(t, err, ErrInvalid)
	_, err = Create(task(oneOff(ScheduledDay, "2026-11-01"), AutoDiscard), today)
	require.ErrorIs(t, err, ErrInvalid)

	r := rand.New(rand.NewPCG(18, 4))
	for range 2000 {
		c := randomCalendar(r)
		tk := Task{Schedule: Schedule{Kind: CalendarKind, Calendar: c}, Policy: MissPolicy(1 + r.IntN(2))}
		res, err := Create(tk, c.From.AddDays(r.IntN(4000)-1000))
		if err != nil {
			continue
		}
		for _, cl := range res.Closed {
			assert.False(t, cl.Existing)
		}
	}
}

// Finding 6. A weekday on a rule that does not use one is refused.
func TestReviewStrayWeekdayRejected(t *testing.T) {
	s := calDayOfMonth(15, 1, "2026-12-01")
	s.Calendar.Weekday = ptr(time.Friday)
	require.ErrorIs(t, s.Validate(), ErrInvalid, "weekday set on a day-of-month rule")
}

// Rolling forward day by day gives the same open occurrence and the same
// records as rolling forward once.
func TestReviewPathIndependence(t *testing.T) {
	r := rand.New(rand.NewPCG(42, 43))
	for i := range 3000 {
		c := randomCalendar(r)
		var s Schedule
		if r.IntN(3) == 0 {
			s = Schedule{Kind: AfterCompletionKind, AfterCompletion: AfterCompletion{
				Interval: Interval{Every: 1 + r.IntN(10), Unit: Unit(1 + r.IntN(4))}, FirstDue: c.From, End: c.End,
			}}
		} else {
			s = Schedule{Kind: CalendarKind, Calendar: c}
		}
		tk := Task{Schedule: s, Policy: MissPolicy(1 + r.IntN(2))}
		created, err := Create(tk, c.From)
		if err != nil {
			continue // a calendar rule with no date before its end
		}
		today := c.From.AddDays(r.IntN(300))

		once, err := RollForward(tk, created.Open, today)
		require.NoError(t, err)

		var stepped []Closed
		open := created.Open
		for d := c.From; !d.After(today); d = d.AddDays(1) {
			res, err := RollForward(tk, open, d)
			require.NoError(t, err)
			for _, cl := range res.Closed {
				cl.Existing = false
				stepped = append(stepped, cl)
			}
			open = res.Open
		}
		var direct []Closed
		for _, cl := range once.Closed {
			cl.Existing = false
			direct = append(direct, cl)
		}
		require.Equal(t, once.Open, open, "case %d %+v today %s", i, tk, today)
		require.Equal(t, direct, stepped, "case %d %+v today %s", i, tk, today)
	}
}

// The date arithmetic agrees with the time package on every supported day.
func TestReviewDateAgainstTime(t *testing.T) {
	if testing.Short() {
		t.Skip("walks every day from year 1 to 9999")
	}
	start := time.Date(1, 1, 1, 0, 0, 0, 0, time.UTC)
	end := time.Date(9999, 12, 31, 0, 0, 0, 0, time.UTC)
	epoch := time.Date(1970, 1, 1, 0, 0, 0, 0, time.UTC)
	for tm := start; !tm.After(end); tm = tm.AddDate(0, 0, 1) {
		d := Date{tm.Year(), tm.Month(), tm.Day()}
		n := int((tm.Unix() - epoch.Unix()) / 86400)
		if !d.Valid() || d.Weekday() != tm.Weekday() || d.days() != n || dateFromDays(n) != d {
			t.Fatalf("%s: valid %v weekday %s want %s, days %d want %d", d, d.Valid(), d.Weekday(), tm.Weekday(), d.days(), n)
		}
	}
}

func TestReviewAddMonthsClamp(t *testing.T) {
	r := rand.New(rand.NewPCG(9, 9))
	for range 200000 {
		d := day("1900-01-01").AddDays(r.IntN(200 * 366))
		n := r.IntN(2400) - 1200
		first := time.Date(d.Year, d.Month, 1, 0, 0, 0, 0, time.UTC).AddDate(0, n, 0)
		want := Date{first.Year(), first.Month(), min(d.Day, DaysIn(first.Year(), first.Month()))}
		require.Equal(t, want, d.AddMonths(n), "%s + %d months", d, n)
	}
}

// Spec, "After a long absence": an auto-discard occurrence whose day has
// passed is closed, and a stays-until-handled occurrence stays on the list
// however long the absence.
func TestLongAbsence(t *testing.T) {
	today := day("2031-06-15") // five and a half years later
	stays := []struct {
		name string
		task Task
		open *Occurrence
		want *Occurrence
	}{
		{"one-off on a day", task(oneOff(ScheduledDay, "2026-12-12"), StaysUntilHandled), occ("2026-12-12"), occ("2026-12-12")},
		{"one-off by a deadline", task(oneOff(Deadline, "2026-12-12"), StaysUntilHandled), occ("2026-12-12"), occ("2026-12-12")},
		{"after completion", task(afterDone(1, Weeks, "2026-12-12"), StaysUntilHandled), occ("2026-12-12"), occ("2026-12-12")},
		// The task stays on the list; its occurrence is the latest arrived one.
		{"calendar", task(calInterval(1, Months, "2026-12-12"), StaysUntilHandled), occ("2026-12-12"), occ("2031-06-12")},
	}
	for _, tt := range stays {
		t.Run("stays until handled, "+tt.name, func(t *testing.T) {
			res, err := RollForward(tt.task, tt.open, today)
			require.NoError(t, err)
			assert.Equal(t, tt.want, res.Open)
			assert.Equal(t, StillOpen, NowSection(tt.task, res.Open, today))
			for _, cl := range res.Closed {
				assert.Equal(t, Superseded, cl.State, "nothing expires under stays until handled")
			}
		})
	}
	autos := []struct {
		name string
		task Task
		open *Occurrence
		want *Occurrence
	}{
		{"one-off", task(oneOff(ScheduledDay, "2026-12-12"), AutoDiscard), occ("2026-12-12"), nil},
		{"after completion", task(afterDone(1, Weeks, "2026-12-12"), AutoDiscard), occ("2026-12-12"), occ("2031-06-21")},
		{"calendar", task(calInterval(1, Months, "2026-12-12"), AutoDiscard), occ("2026-12-12"), occ("2031-07-12")},
	}
	for _, tt := range autos {
		t.Run("auto-discard, "+tt.name, func(t *testing.T) {
			res, err := RollForward(tt.task, tt.open, today)
			require.NoError(t, err)
			assert.Equal(t, tt.want, res.Open)
			require.NotEmpty(t, res.Closed)
			assert.Equal(t, Closed{Due: day("2026-12-12"), State: Expired, On: day("2026-12-12"), Existing: true}, res.Closed[0])
			for _, cl := range res.Closed[1:] {
				assert.False(t, cl.Due.Before(today.AddDays(-RecordWindowDays)), "recorded only for the last 366 days")
			}
		})
	}
}

// Acting on an occurrence the member saw, after something else stored its
// replacement, is refused instead of completing the replacement.
func TestActOnReplacedOccurrenceSeen(t *testing.T) {
	tk := task(calInterval(1, Weeks, "2026-12-02"), AutoDiscard)
	res, err := Act(tk, occ("2026-12-09"), day("2026-12-02"), Done, day("2026-12-03"))
	require.ErrorIs(t, err, ErrStale)
	assert.Empty(t, res.Closed)
	assert.Nil(t, res.Open)

	res, err = Act(tk, occ("2026-12-09"), day("2026-12-09"), Done, day("2026-12-09"))
	require.NoError(t, err)
	assert.Equal(t, occ("2026-12-16"), res.Open)
}

// An undated one-off is seen as the zero date; a dated one is not that one.
func TestActSeenUndated(t *testing.T) {
	tk := task(oneOff(NoDate, ""), StaysUntilHandled)
	_, err := Act(tk, &Occurrence{}, day("2026-12-02"), Done, day("2026-12-03"))
	require.ErrorIs(t, err, ErrStale)
	_, err = Act(tk, &Occurrence{}, Date{}, Done, day("2026-12-03"))
	require.NoError(t, err)
}

// The editor of a paused task previews the dates of a resume today, and the
// task stays paused.
func TestPreviewPaused(t *testing.T) {
	today := day("2026-12-05")
	tk := paused(task(calInterval(2, Weeks, "2026-12-01"), AutoDiscard))
	got, err := Preview(tk, today, 3)
	require.NoError(t, err)
	res, err := Resume(tk, today)
	require.NoError(t, err)
	require.NotNil(t, res.Open)
	require.Len(t, got, 3)
	assert.Equal(t, res.Open.Due, got[0])
	assert.True(t, tk.Paused)

	ac := paused(task(afterDone(1, Weeks, "2026-11-01"), StaysUntilHandled))
	got, err = Preview(ac, today, 3)
	require.NoError(t, err)
	assert.Equal(t, days("2026-12-05", "2026-12-12", "2026-12-19"), got)
}
