package postgres

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

func weekday(w time.Weekday) *time.Weekday { return &w }

// Every calendar pattern, and the miss policy, are stored and read back as
// they were given, by every read.
func TestCalendarTasksAreStored(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	tasks, occurrences := NewTaskRepository(), NewOccurrenceRepository()
	from := schedule.Date{Year: 2026, Month: time.December, Day: 1}
	cal := func(c schedule.Calendar) schedule.Schedule {
		c.From = from
		return schedule.Schedule{Kind: schedule.CalendarKind, Calendar: c}
	}
	schedules := []schedule.Schedule{
		cal(schedule.Calendar{Pattern: schedule.EveryInterval, Every: 2, Unit: schedule.Weeks}),
		cal(schedule.Calendar{Pattern: schedule.EveryInterval, Every: 999, Unit: schedule.Days, End: schedule.Date{Year: 2027, Month: time.June, Day: 30}}),
		cal(schedule.Calendar{Pattern: schedule.ChosenWeekdays, Every: 1, Weekdays: []time.Weekday{time.Monday, time.Thursday, time.Sunday}}),
		cal(schedule.Calendar{Pattern: schedule.DayOfMonth, Every: 3, DayOfMonth: 31}),
		cal(schedule.Calendar{Pattern: schedule.NthWeekday, Every: 1, Ordinal: schedule.Last, Weekday: weekday(time.Sunday)}),
		cal(schedule.Calendar{Pattern: schedule.NthWeekday, Every: 12, Ordinal: 2, Weekday: weekday(time.Tuesday)}),
	}
	var task store.Task
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		var err error
		task, err = tasks.Create(ctx, newID(), store.TaskFields{Title: "Bins", Schedule: schedules[0]}, at)
		require.NoError(t, err)
		assert.Equal(t, schedules[0], task.Schedule)
		assert.Equal(t, schedule.AutoDiscard, task.Policy, "left out, a calendar task's default")
		for _, s := range schedules {
			got, err := tasks.Update(ctx, task.ID, store.TaskFields{Title: "Bins", Schedule: s, Policy: schedule.StaysUntilHandled}, at)
			require.NoError(t, err)
			assert.Equal(t, s, got.Schedule)
			assert.Equal(t, schedule.StaysUntilHandled, got.Policy)
			got, err = tasks.Get(ctx, task.ID)
			require.NoError(t, err)
			assert.Equal(t, s, got.Schedule)
		}
		// Weekdays come back Monday first, whatever order they were given in.
		given := cal(schedule.Calendar{Pattern: schedule.ChosenWeekdays, Every: 2, Weekdays: []time.Weekday{time.Sunday, time.Wednesday}})
		got, err := tasks.Update(ctx, task.ID, store.TaskFields{Title: "Bins", Schedule: given, Policy: schedule.AutoDiscard}, at)
		require.NoError(t, err)
		assert.Equal(t, []time.Weekday{time.Wednesday, time.Sunday}, got.Schedule.Calendar.Weekdays)
		_, err = occurrences.Open(ctx, newID(), task.ID, from, at)
		return err
	}))
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		list, err := occurrences.ListOpen(ctx)
		require.NoError(t, err)
		require.Len(t, list, 1)
		assert.Equal(t, schedule.CalendarKind, list[0].Task.Schedule.Kind, "Now reads the rule too")
		assert.Equal(t, schedule.AutoDiscard, list[0].Task.Policy, "and the policy")
		got, err := tasks.GetForUpdate(ctx, task.ID)
		require.NoError(t, err)
		assert.Equal(t, schedule.AutoDiscard, got.Policy)

		// To one-off and back: the calendar columns are emptied.
		got, err = tasks.Update(ctx, task.ID, store.TaskFields{Title: "Bins", Schedule: noDate}, at)
		require.NoError(t, err)
		assert.Equal(t, noDate, got.Schedule)
		assert.Equal(t, schedule.StaysUntilHandled, got.Policy, "left out, a one-off task's default")
		got, err = tasks.Update(ctx, task.ID, store.TaskFields{Title: "Bins", Schedule: schedules[3], Policy: schedule.AutoDiscard}, at)
		require.NoError(t, err)
		assert.Equal(t, schedules[3], got.Schedule)

		_, err = tasks.Create(ctx, newID(), store.TaskFields{Title: "x", Schedule: schedule.Schedule{Kind: schedule.CalendarKind}}, at)
		assert.ErrorIs(t, err, errUnstorableSchedule, "a calendar schedule without its rule")
		return nil
	}))
}

// The table refuses a calendar rule that is not whole, a miss policy it
// does not know, and an expired occurrence that a member acted on or that
// is recorded on another day than its own.
func TestCalendarTaskTableRules(t *testing.T) {
	d := newTestDB(t)
	member := d.household(t, "a@example.com")
	insert := func(cols string, vals ...any) error {
		args := []any{newID(), at}
		args = append(args, vals...)
		ph := ""
		for i := range vals {
			ph += ", $" + string(rune('3'+i))
		}
		_, err := d.owner.Exec(t.Context(), `INSERT INTO tasks (id, title, schedule_kind, created_at, updated_at, `+cols+`) VALUES ($1, 't', 'calendar', $2, $2`+ph+`)`, args...)
		return err
	}
	const interval = "calendar_pattern, calendar_every, calendar_unit, calendar_from"
	require.NoError(t, insert(interval, "interval", 1, "days", "2026-12-01"))
	require.NoError(t, insert("calendar_pattern, calendar_every, calendar_weekdays, calendar_from", "weekdays", 1, 127, "2026-12-01"))
	require.NoError(t, insert("calendar_pattern, calendar_every, calendar_day_of_month, calendar_from", "day_of_month", 1, 31, "2026-12-01"))
	require.NoError(t, insert("calendar_pattern, calendar_every, calendar_ordinal, calendar_weekday, calendar_from", "nth_weekday", 1, -1, "sunday", "2026-12-01"))
	require.NoError(t, insert(interval+", schedule_end", "interval", 1, "days", "2026-12-01", "2026-12-01"), "an end on its first day")
	for name, err := range map[string]error{
		"a known pattern":                  insert(interval, "fortnightly", 1, "days", "2026-12-01"),
		"every 1 at least":                 insert(interval, "interval", 0, "days", "2026-12-01"),
		"every 999 at most":                insert(interval, "interval", 1000, "days", "2026-12-01"),
		"the rule has its from date":       insert("calendar_pattern, calendar_every, calendar_unit", "interval", 1, "days"),
		"a from date is a real day":        insert(interval, "interval", 1, "days", "infinity"),
		"an interval has its unit":         insert("calendar_pattern, calendar_every, calendar_from", "interval", 1, "2026-12-01"),
		"an interval has no weekdays":      insert(interval+", calendar_weekdays", "interval", 1, "days", "2026-12-01", 1),
		"at least one weekday":             insert("calendar_pattern, calendar_every, calendar_weekdays, calendar_from", "weekdays", 1, 0, "2026-12-01"),
		"seven weekdays at most":           insert("calendar_pattern, calendar_every, calendar_weekdays, calendar_from", "weekdays", 1, 128, "2026-12-01"),
		"a day of the month up to 31":      insert("calendar_pattern, calendar_every, calendar_day_of_month, calendar_from", "day_of_month", 1, 32, "2026-12-01"),
		"a known ordinal":                  insert("calendar_pattern, calendar_every, calendar_ordinal, calendar_weekday, calendar_from", "nth_weekday", 1, 5, "sunday", "2026-12-01"),
		"the nth weekday has its weekday":  insert("calendar_pattern, calendar_every, calendar_ordinal, calendar_from", "nth_weekday", 1, 1, "2026-12-01"),
		"a known weekday":                  insert("calendar_pattern, calendar_every, calendar_ordinal, calendar_weekday, calendar_from", "nth_weekday", 1, 1, "funday", "2026-12-01"),
		"an end is not before the from":    insert(interval+", schedule_end", "interval", 1, "days", "2026-12-01", "2026-11-30"),
		"no one-off columns on a calendar": insert(interval+", one_off_mode", "interval", 1, "days", "2026-12-01", "no_date"),
		"no after-completion columns":      insert(interval+", after_completion_every", "interval", 1, "days", "2026-12-01", 1),
		"a known miss policy":              insert(interval+", miss_policy", "interval", 1, "days", "2026-12-01", "forgotten"),
	} {
		assert.Equal(t, "23514", pgCode(err), name)
	}
	_, err := d.owner.Exec(t.Context(), `INSERT INTO tasks (id, title, schedule_kind, one_off_mode, calendar_every, created_at, updated_at) VALUES ($1, 't', 'one_off', 'no_date', 1, $2, $2)`, newID(), at)
	assert.Equal(t, "23514", pgCode(err), "no calendar columns on a one-off task")
	oneOff := func(mode, date, policy any) error {
		_, err := d.owner.Exec(t.Context(), `INSERT INTO tasks (id, title, schedule_kind, one_off_mode, one_off_date, miss_policy, created_at, updated_at) VALUES ($1, 't', 'one_off', $3, $4, $5, $2, $2)`,
			newID(), at, mode, date, policy)
		return err
	}
	require.NoError(t, oneOff("scheduled_day", "2026-12-06", "auto_discard"), "a dated one-off may auto-discard")
	require.NoError(t, oneOff("no_date", nil, "stays_until_handled"))
	assert.Equal(t, "23514", pgCode(oneOff("no_date", nil, "auto_discard")), "an undated one-off always stays until handled")

	task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: onDay})
	expire := func(due any, on string, by any) error {
		_, err := d.owner.Exec(t.Context(), `INSERT INTO occurrences (id, task_id, state, due, acted_on, acted_at, acted_by, created_at) VALUES ($1, $2, 'expired', $3, $4, $5, $6, $5)`,
			newID(), task.ID, due, on, at, by)
		return err
	}
	require.NoError(t, expire("2026-12-06", "2026-12-06", nil))
	assert.Equal(t, "23514", pgCode(expire(nil, "2026-12-06", nil)), "an expired occurrence has a date")
	assert.Equal(t, "23514", pgCode(expire("2026-12-06", "2026-12-07", nil)), "an expired occurrence is recorded on its own date")
	assert.Equal(t, "23514", pgCode(expire("2026-12-06", "2026-12-06", member)), "nobody expires an occurrence")
}

// The closures an engine step produced without a stored occurrence (the
// days missed while nobody looked) are recorded in one go; nothing but an
// expired or superseded one can be recorded that way.
func TestMissedOccurrencesAreRecorded(t *testing.T) {
	d := newTestDB(t)
	d.household(t, "a@example.com")
	task, _ := d.addTask(t, store.TaskFields{Title: "t", Schedule: onDay})
	day := func(n int) schedule.Date { return schedule.Date{Year: 2026, Month: time.December, Day: n} }
	occurrences := NewOccurrenceRepository()
	closed := []store.ClosedOccurrence{
		{ID: newID(), Due: day(1), State: schedule.Expired, On: day(1)},
		{ID: newID(), Due: day(2), State: schedule.Superseded, On: day(3)},
	}
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return occurrences.Record(ctx, task.ID, closed, at)
	}))
	rows, err := d.owner.Query(t.Context(), `SELECT id, state, due::text, acted_on::text, acted_by IS NULL, acted_at FROM occurrences WHERE task_id = $1 AND state <> 'open' ORDER BY due`, task.ID)
	require.NoError(t, err)
	type row struct {
		id             uuid.UUID
		state, due, on string
		nobody         bool
		actedAt        time.Time
	}
	var got []row
	for rows.Next() {
		var r row
		require.NoError(t, rows.Scan(&r.id, &r.state, &r.due, &r.on, &r.nobody, &r.actedAt))
		r.actedAt = r.actedAt.UTC()
		got = append(got, r)
	}
	require.NoError(t, rows.Err())
	assert.Equal(t, []row{
		{closed[0].ID, "expired", "2026-12-01", "2026-12-01", true, at},
		{closed[1].ID, "superseded", "2026-12-02", "2026-12-03", true, at},
	}, got)

	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return occurrences.Record(ctx, task.ID, nil, at)
	}), "nothing to record")
	for _, s := range []schedule.State{schedule.Open, schedule.Done, schedule.Discarded} {
		err := d.in(t, func(ctx context.Context) error {
			return occurrences.Record(ctx, task.ID, []store.ClosedOccurrence{{ID: newID(), Due: day(4), State: s, On: day(4)}}, at)
		})
		assert.Error(t, err, "%v is not recorded this way", s)
	}
	err = d.in(t, func(ctx context.Context) error {
		return occurrences.Record(ctx, task.ID, []store.ClosedOccurrence{{ID: newID(), State: schedule.Superseded, On: day(5)}}, at)
	})
	assert.Error(t, err, "a missed occurrence has a date")
	long := make([]store.ClosedOccurrence, store.MaxRecorded+1)
	for i := range long {
		long[i] = store.ClosedOccurrence{ID: newID(), Due: day(1), State: schedule.Superseded, On: day(2)}
	}
	err = d.in(t, func(ctx context.Context) error { return occurrences.Record(ctx, task.ID, long, at) })
	assert.Error(t, err, "more than a year's worth at once")
	require.NoError(t, d.in(t, func(ctx context.Context) error {
		return occurrences.Record(ctx, task.ID, long[:store.MaxRecorded], at)
	}), "up to the cap")
	assert.Equal(t, 2+store.MaxRecorded, count(t, t.Context(), d.owner, `SELECT count(*) FROM occurrences WHERE task_id = $1 AND state <> 'open'`, task.ID))
}

// The tasks are due to be brought up to date from the moment the household was
// told. A next time worked out for a time zone the household no longer has is
// not written: the change of zone made the tasks due, and the stale value
// would hide that from the job.
func TestTheHouseholdKnowsWhenItsTasksAreDue(t *testing.T) {
	d := newTestDB(t)
	households := NewHouseholdRepository()
	due := func(now time.Time) bool {
		t.Helper()
		var due bool
		require.NoError(t, d.in(t, func(ctx context.Context) (err error) {
			due, err = households.RollForwardIsDue(ctx, now)
			return err
		}))
		return due
	}
	set := func(next time.Time, zone string) bool {
		t.Helper()
		var written bool
		require.NoError(t, d.in(t, func(ctx context.Context) (err error) {
			written, err = households.SetRollForwardAt(ctx, next, zone)
			return err
		}))
		return written
	}
	assert.False(t, due(at), "no household")
	d.household(t, "a@example.com")
	assert.True(t, due(at), "a new household is due at once")

	next := at.Add(20 * time.Hour)
	assert.True(t, set(next, "Europe/Paris"))
	assert.False(t, due(next.Add(-time.Microsecond)))
	assert.True(t, due(next))
	assert.True(t, set(at.Add(time.Hour), "Europe/Paris"))
	assert.True(t, due(at.Add(time.Hour)), "moved back")

	changed := at.Add(30 * time.Minute)
	require.NoError(t, d.in(t, func(ctx context.Context) error { return households.SetTimeZone(ctx, "Asia/Tokyo", changed) }))
	assert.True(t, due(changed), "a change of zone makes them due")
	assert.False(t, set(next, "Europe/Paris"), "worked out before the change")
	assert.True(t, due(changed))
	assert.True(t, set(next, "Asia/Tokyo"))
	assert.False(t, due(changed))

	require.NoError(t, d.in(t, func(ctx context.Context) error { return households.PutOffRollForward(ctx, next.Add(time.Hour)) }))
	assert.False(t, due(next))
	assert.True(t, due(next.Add(time.Hour)))
}
