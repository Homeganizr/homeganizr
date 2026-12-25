package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// The fixture's day is Sunday 6 December 2026 in Auckland: the window is
// 7 December to 10 January 2027, both included.

func jan(d int) schedule.Date { return schedule.Date{Year: 2027, Month: time.January, Day: d} }

func afterDone(firstDue schedule.Date, end schedule.Date) schedule.Schedule {
	return schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
		Interval: schedule.Interval{Every: 1, Unit: schedule.Weeks}, FirstDue: firstDue, End: end,
	}}
}

func dailyUntil(end schedule.Date) schedule.Schedule {
	s := daily()
	s.Calendar.End = end
	return s
}

func (f tasksFixture) upcoming(t *testing.T, ctx context.Context) service.Upcoming {
	t.Helper()
	up, err := f.svc.GetUpcoming(ctx)
	require.NoError(t, err)
	return up
}

// rowsOf are the entries' titles by date, in order, a projection marked "~".
func rowsOf(up service.Upcoming) map[schedule.Date][]string {
	out := map[schedule.Date][]string{}
	for _, d := range up.Days {
		for _, e := range d.Entries {
			title := e.Occurrence.Task.Title
			if !e.Actionable {
				title = "~" + title
			}
			out[d.Date] = append(out[d.Date], title)
		}
	}
	return out
}

func (f tasksFixture) entryOf(t *testing.T, up service.Upcoming, title string, date schedule.Date) service.UpcomingEntry {
	t.Helper()
	for _, d := range up.Days {
		for _, e := range d.Entries {
			if e.Occurrence.Task.Title == title && d.Date == date {
				return e
			}
		}
	}
	require.Failf(t, "no such entry", "%s on %s", title, date)
	return service.UpcomingEntry{}
}

// Each row of the table in the product document.
func TestUpcomingWhichDatesOfWhichTask(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.create(t, ctx, "one-off today", onDay(6))
	oneOff := f.create(t, ctx, "one-off later", onDay(9))
	deadline := f.create(t, ctx, "deadline later", byDeadline(11))
	f.create(t, ctx, "deadline today", byDeadline(6))
	f.create(t, ctx, "no date", noDate())
	after := f.create(t, ctx, "after done", afterDone(day(12), schedule.Date{}))
	f.create(t, ctx, "after done today", afterDone(day(6), schedule.Date{}))
	cal := f.create(t, ctx, "calendar", weekly(time.Thursday))

	up := f.upcoming(t, ctx)
	assert.Equal(t, day(6), up.Today)
	assert.Equal(t, day(7), up.From)
	assert.Equal(t, jan(10), up.To)
	assert.Equal(t, map[schedule.Date][]string{
		day(9):  {"one-off later"},
		day(10): {"calendar"},
		day(11): {"deadline later"},
		day(12): {"after done"},
		day(17): {"~calendar"},
		day(24): {"~calendar"},
		day(31): {"~calendar"},
		jan(7):  {"~calendar"},
	}, rowsOf(up))
	// Dates ascend; a day with nothing is not there.
	for i := 1; i < len(up.Days); i++ {
		assert.True(t, up.Days[i-1].Date.Before(up.Days[i].Date))
	}

	e := f.entryOf(t, up, "one-off later", day(9))
	assert.True(t, e.Actionable)
	assert.False(t, e.Deadline)
	assert.Equal(t, f.openOf(t, ctx, oneOff.ID).ID, e.Occurrence.ID)
	e = f.entryOf(t, up, "deadline later", day(11))
	assert.True(t, e.Deadline, "flagged as a deadline")
	assert.True(t, e.Actionable)
	assert.Equal(t, f.openOf(t, ctx, deadline.ID).ID, e.Occurrence.ID)
	e = f.entryOf(t, up, "after done", day(12))
	assert.True(t, e.Actionable)
	assert.Equal(t, f.openOf(t, ctx, after.ID).ID, e.Occurrence.ID)

	// A calendar task: its open occurrence acts, the later dates do not and
	// carry no occurrence.
	e = f.entryOf(t, up, "calendar", day(10))
	assert.True(t, e.Actionable)
	assert.Equal(t, f.openOf(t, ctx, cal.ID).ID, e.Occurrence.ID)
	for _, d := range []schedule.Date{day(17), day(24), day(31), jan(7)} {
		p := f.entryOf(t, up, "~calendar"[1:], d)
		assert.False(t, p.Actionable)
		assert.Equal(t, uuid.Nil, p.Occurrence.ID, "a projection has no occurrence")
		assert.Equal(t, d, p.Occurrence.Due)
		assert.Equal(t, cal.ID, p.Occurrence.Task.ID)
	}
}

func TestUpcomingWindowEdges(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.create(t, ctx, "today", onDay(6))
	f.create(t, ctx, "tomorrow", onDay(7))
	f.createWith(t, ctx, service.TaskInput{Title: "day 35", Schedule: schedule.Schedule{
		Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: jan(10)}}})
	f.createWith(t, ctx, service.TaskInput{Title: "day 36", Schedule: schedule.Schedule{
		Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: jan(11)}}})
	f.createWith(t, ctx, service.TaskInput{Title: "deadline 36", Schedule: schedule.Schedule{
		Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.Deadline, Date: jan(11)}}})
	f.create(t, ctx, "after done 35", afterDone(jan(10), schedule.Date{}))
	f.create(t, ctx, "after done 36", afterDone(jan(11), schedule.Date{}))
	// Every Saturday: the 36th day is Monday, so use a rule that lands on
	// both edges: every day, ending the day after the window.
	f.create(t, ctx, "daily", dailyUntil(jan(11)))

	up := f.upcoming(t, ctx)
	rows := rowsOf(up)
	assert.Equal(t, []string{"tomorrow", "~daily"}, rows[day(7)], "tomorrow is in")
	assert.Equal(t, []string{"day 35", "after done 35", "~daily"}, rows[jan(10)], "today plus 35 is in")
	assert.NotContains(t, rows, day(6), "today is not")
	assert.NotContains(t, rows, jan(11), "today plus 36 is not")
	assert.Len(t, up.Days, 35, "a daily task fills the window and nothing else")
	assert.Equal(t, day(7), up.Days[0].Date)
	assert.Equal(t, jan(10), up.Days[34].Date)
}

func TestUpcomingEndDateInsideTheWindow(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.create(t, ctx, "ends", weekly(time.Monday, time.Thursday))
	f.create(t, ctx, "ends soon", dailyUntil(day(9)))
	s := weekly(time.Monday, time.Thursday)
	s.Calendar.End = day(17)
	f.create(t, ctx, "weekly until 17", s)

	rows := rowsOf(f.upcoming(t, ctx))
	assert.Equal(t, []string{"~ends soon"}, filterTitle(rows[day(8)], "ends soon"), "ended: projections up to the end date")
	assert.Equal(t, []string{"~ends soon"}, filterTitle(rows[day(9)], "ends soon"))
	assert.Empty(t, filterTitle(rows[day(10)], "ends soon"), "nothing after its end date")
	assert.Equal(t, []string{"~weekly until 17"}, filterTitle(rows[day(14)], "weekly until 17"))
	assert.Equal(t, []string{"~weekly until 17"}, filterTitle(rows[day(17)], "weekly until 17"))
	assert.Empty(t, filterTitle(rows[day(21)], "weekly until 17"))
}

// filterTitle keeps the rows of one task, written with or without the mark.
func filterTitle(rows []string, title string) []string {
	var out []string
	for _, r := range rows {
		if r == title || r == "~"+title {
			out = append(out, r)
		}
	}
	return out
}

// A calendar task whose open occurrence is on Now (today's, or one left
// open from before) has projections only.
func TestUpcomingCalendarTaskOpenOnNow(t *testing.T) {
	f, ctx := newTasksFixture(t)
	today := f.create(t, ctx, "open today", daily())
	require.Equal(t, day(6), f.openOf(t, ctx, today.ID).Due)
	left := f.createWith(t, ctx, service.TaskInput{Title: "left open", Schedule: weekly(time.Monday), Policy: schedule.StaysUntilHandled})
	require.Equal(t, day(7), f.openOf(t, ctx, left.ID).Due)
	f.clock.Advance(48 * time.Hour) // Tuesday the 8th: Monday's is still open, on Now

	up := f.upcoming(t, ctx)
	assert.Equal(t, day(8), up.Today)
	assert.Equal(t, []string{"~open today"}, filterTitle(rowsOf(up)[day(9)], "open today"))
	assert.Equal(t, day(7), f.openOf(t, ctx, left.ID).Due, "still open")
	for _, d := range up.Days {
		for _, e := range d.Entries {
			assert.False(t, e.Actionable, "%s on %s: its open occurrence is on Now", e.Occurrence.Task.Title, d.Date)
			assert.Equal(t, uuid.Nil, e.Occurrence.ID)
		}
	}
	assert.Equal(t, []string{"~left open"}, filterTitle(rowsOf(up)[day(14)], "left open"))
	assert.NotContains(t, rowsOf(up), day(8), "today is on Now")
}

func TestUpcomingOrderInsideADate(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.createAt(t, ctx, "old, no time", onDay(9), "")
	f.createAt(t, ctx, "evening", onDay(9), "19:30")
	f.createAt(t, ctx, "new, no time", onDay(9), "")
	f.createAt(t, ctx, "early", byDeadline(9), "06:00")
	f.createAt(t, ctx, "evening, younger", onDay(9), "19:30")
	f.createAt(t, ctx, "other day", onDay(8), "23:00")
	f.createAt(t, ctx, "calendar", weekly(time.Wednesday), "12:00") // the 9th

	up := f.upcoming(t, ctx)
	assert.Equal(t, []string{"early", "calendar", "evening", "evening, younger", "old, no time", "new, no time"}, titlesOf(up.Days[1].Entries))
	assert.Equal(t, day(8), up.Days[0].Date)
	assert.Equal(t, day(9), up.Days[1].Date)
}

func titlesOf(es []service.UpcomingEntry) []string {
	out := make([]string, len(es))
	for i, e := range es {
		out[i] = e.Occurrence.Task.Title
	}
	return out
}

func TestUpcomingCarriesTheTimeOfDay(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.createAt(t, ctx, "timed", weekly(time.Wednesday), "07:45")
	up := f.upcoming(t, ctx)
	require.Len(t, up.Days, 5)
	for _, d := range up.Days {
		assert.Equal(t, "07:45", d.Entries[0].Occurrence.Task.TimeOfDay.String())
	}
}

// Nothing the household left behind is on Upcoming.
func TestUpcomingHoldsOnlyWhatIsStillToDo(t *testing.T) {
	f, ctx := newTasksFixture(t)
	done := f.create(t, ctx, "done", onDay(9))
	gone := f.create(t, ctx, "discarded", onDay(9))
	f.create(t, ctx, "kept", onDay(9))
	_, err := f.svc.Complete(ctx, f.openOf(t, ctx, done.ID).ID)
	require.NoError(t, err)
	_, err = f.svc.Discard(ctx, f.openOf(t, ctx, gone.ID).ID)
	require.NoError(t, err)
	assert.Equal(t, map[schedule.Date][]string{day(9): {"kept"}}, rowsOf(f.upcoming(t, ctx)))
}

func TestUpcomingWithNothingComing(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.create(t, ctx, "whenever", noDate())
	up := f.upcoming(t, ctx)
	assert.NotNil(t, up.Days)
	assert.Empty(t, up.Days)
}

func TestUpcomingNeedsASignedInMember(t *testing.T) {
	f, _ := newTasksFixture(t)
	_, err := f.svc.GetUpcoming(t.Context())
	assert.Error(t, err)
}

// Reading Upcoming brings the household up to date, as reading Now does: an
// auto-discard occurrence whose day has passed is gone, and the household's
// screens are told.
func TestUpcomingBringsTheHouseholdUpToDate(t *testing.T) {
	f, ctx := newTasksFixture(t)
	task := f.create(t, ctx, "bins", weekly(time.Monday)) // calendar: auto-discard
	first := f.openOf(t, ctx, task.ID)
	require.Equal(t, day(7), first.Due)
	f.clock.Advance(48 * time.Hour) // Tuesday the 8th

	up := f.upcoming(t, ctx)
	assert.Equal(t, schedule.Expired, f.repo.occurrences[first.ID].State)
	assert.Equal(t, day(14), f.openOf(t, ctx, task.ID).Due)
	assert.Equal(t, []string{"bins"}, rowsOf(up)[day(14)])
	assert.NotEmpty(t, f.pub.msgs, "open screens were told")
	for _, d := range up.Days {
		assert.NotEqual(t, day(7), d.Date, "what expired is nowhere")
	}
}

// Completing or discarding a future occurrence works for every kind and
// gives the right next date; undo takes the next one back.
func TestActingEarlyOnAFutureOccurrence(t *testing.T) {
	for _, how := range []string{"complete", "discard"} {
		act := func(f tasksFixture, ctx context.Context, occ uuid.UUID) (schedule.Date, error) {
			if how == "complete" {
				next, err := f.svc.Complete(ctx, occ)
				return next.Date, err
			}
			next, err := f.svc.Discard(ctx, occ)
			return next.Date, err
		}
		t.Run(how+" calendar", func(t *testing.T) {
			f, ctx := newTasksFixture(t)
			task := f.create(t, ctx, "bins", weekly(time.Thursday))
			up := f.upcoming(t, ctx)
			occ := f.entryOf(t, up, "bins", day(10))
			require.True(t, occ.Actionable)

			next, err := act(f, ctx, occ.Occurrence.ID)
			require.NoError(t, err)
			assert.Equal(t, day(17), next, "the following calendar date, unmoved")
			up = f.upcoming(t, ctx)
			assert.Equal(t, map[schedule.Date][]string{
				day(17): {"bins"}, day(24): {"~bins"}, day(31): {"~bins"}, jan(7): {"~bins"},
			}, rowsOf(up), "the next one can now be acted on, the rest are as they were")
			assert.Equal(t, f.openOf(t, ctx, task.ID).ID, f.entryOf(t, up, "bins", day(17)).Occurrence.ID)

			require.NoError(t, f.svc.Undo(ctx, occ.Occurrence.ID))
			up = f.upcoming(t, ctx)
			assert.Equal(t, occ.Occurrence.ID, f.entryOf(t, up, "bins", day(10)).Occurrence.ID)
			assert.Equal(t, []string{"bins"}, rowsOf(up)[day(10)])
			assert.Equal(t, []string{"~bins"}, rowsOf(up)[day(17)], "the following date is a projection again")
			assert.Equal(t, uuid.Nil, f.entryOf(t, up, "bins", day(17)).Occurrence.ID)
		})
		t.Run(how+" after completion", func(t *testing.T) {
			f, ctx := newTasksFixture(t)
			f.create(t, ctx, "filter", afterDone(day(20), schedule.Date{}))
			up := f.upcoming(t, ctx)
			occ := f.entryOf(t, up, "filter", day(20))
			require.True(t, occ.Actionable)

			next, err := act(f, ctx, occ.Occurrence.ID)
			require.NoError(t, err)
			assert.Equal(t, day(13), next, "one interval after today, not after its date")
			up = f.upcoming(t, ctx)
			assert.Equal(t, map[schedule.Date][]string{day(13): {"filter"}}, rowsOf(up))

			require.NoError(t, f.svc.Undo(ctx, occ.Occurrence.ID))
			assert.Equal(t, map[schedule.Date][]string{day(20): {"filter"}}, rowsOf(f.upcoming(t, ctx)))
		})
		t.Run(how+" one-off", func(t *testing.T) {
			f, ctx := newTasksFixture(t)
			f.create(t, ctx, "letter", onDay(20))
			f.create(t, ctx, "form", byDeadline(21))
			up := f.upcoming(t, ctx)
			occ := f.entryOf(t, up, "letter", day(20))
			require.True(t, occ.Actionable)

			next, err := act(f, ctx, occ.Occurrence.ID)
			require.NoError(t, err)
			assert.True(t, next.IsZero(), "nothing follows")
			assert.Equal(t, map[schedule.Date][]string{day(21): {"form"}}, rowsOf(f.upcoming(t, ctx)))

			require.NoError(t, f.svc.Undo(ctx, occ.Occurrence.ID))
			assert.Equal(t, map[schedule.Date][]string{day(20): {"letter"}, day(21): {"form"}}, rowsOf(f.upcoming(t, ctx)))
		})
	}
}

// A task is in Upcoming's tasks once, with its entries referring to it, and
// only when it has an entry; the oldest first.
func TestUpcomingListsEachTaskOnce(t *testing.T) {
	f, ctx := newTasksFixture(t)
	f.create(t, ctx, "first", weekly(time.Thursday))
	f.create(t, ctx, "second", onDay(9))
	f.create(t, ctx, "no entry", noDate())
	f.createWith(t, ctx, service.TaskInput{Title: "too far", Schedule: schedule.Schedule{
		Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.ScheduledDay, Date: jan(11)}}})

	up := f.upcoming(t, ctx)
	require.Len(t, up.Tasks, 2, "a task with nothing in the window is not here")
	assert.Equal(t, "first", up.Tasks[0].Task.Title)
	assert.Equal(t, "second", up.Tasks[1].Task.Title)
	count := map[string]int{}
	for _, d := range up.Days {
		for _, e := range d.Entries {
			count[e.Occurrence.Task.Title]++
		}
	}
	assert.Equal(t, map[string]int{"first": 5, "second": 1}, count, "the weekly task is on five dates and in tasks once")
}

// A stored task the engine refuses to project is left out of Upcoming, with
// every row it would have had, and logged once at Error with its id; the rest
// of the household is there.
func TestUpcomingLeavesOutATaskTheEngineRefuses(t *testing.T) {
	f, ctx := newTasksFixture(t)
	bad := f.create(t, ctx, "bad", daily())
	f.create(t, ctx, "good", weekly(time.Thursday))
	stored := f.repo.tasks[bad.ID]
	stored.Schedule.Calendar.Every = 0 // what no engine can project
	f.repo.tasks[bad.ID] = stored

	up := f.upcoming(t, ctx)
	require.Len(t, up.Tasks, 1)
	assert.Equal(t, "good", up.Tasks[0].Task.Title)
	for _, d := range up.Days {
		for _, e := range d.Entries {
			assert.Equal(t, "good", e.Occurrence.Task.Title, "no row of the bad task, projections included")
		}
	}
	assert.NotEmpty(t, up.Days)
	line := f.logs.One("task left out of Upcoming: its dates cannot be worked out")
	assert.Equal(t, "ERROR", line.Level)
	assert.Equal(t, bad.ID.String(), line.Str(observability.KeyTaskID))
}

// A task that could not be brought up to date is left out of Upcoming as it
// is of Now, projections included, and logged.
func TestUpcomingLeavesOutATaskThatCouldNotBeBroughtUpToDate(t *testing.T) {
	f, ctx := newTasksFixture(t)
	h := f.withTurn()
	tasks := []store.Task{f.create(t, ctx, "a", daily()), f.create(t, ctx, "b", daily())}
	f.clock.Advance(24 * time.Hour) // Monday 7th
	h.next = f.clock.Now().Add(-time.Minute)
	f.svc.Tasks = failingTask{f.repo, tasks[1].ID}
	_, _, err := f.runJob(t, ctx)
	require.Error(t, err)

	up := f.upcoming(t, ctx)
	require.Len(t, up.Tasks, 1)
	assert.Equal(t, "a", up.Tasks[0].Task.Title)
	for _, d := range up.Days {
		for _, e := range d.Entries {
			assert.Equal(t, "a", e.Occurrence.Task.Title, "nothing of b, not even a projection")
		}
	}
	left := f.logs.One("occurrence left out: its task could not be brought up to date")
	assert.Equal(t, "ERROR", left.Level)
	assert.Equal(t, tasks[1].ID.String(), left.Str(observability.KeyTaskID))
}
