package service

import (
	"context"
	"log/slog"
	"slices"

	"github.com/homeganizr/homeganizr/backend/internal/auth"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// UpcomingDays is how many days Upcoming covers, from tomorrow.
const UpcomingDays = 35

// Upcoming is what is planned for the UpcomingDays days that start tomorrow.
type Upcoming struct {
	Today schedule.Date
	// From and To are the first and last day of the window, both included.
	From, To schedule.Date
	// Tasks are the tasks that have an entry in the window, each once, the
	// oldest first: the one place a task's title, schedule, time of day,
	// assignee and room are given. Occurrence.ID and Due are those of its
	// open occurrence, not of any entry.
	Tasks []store.NowOccurrence
	// Days are the dates with something planned, the earliest first.
	Days []UpcomingDay
}

// UpcomingDay is one date of the window and its entries, in the order they
// are due.
type UpcomingDay struct {
	Date    schedule.Date
	Entries []UpcomingEntry
}

// UpcomingEntry is one task on one date. Occurrence.Due is that date.
// Occurrence.ID is the task's open occurrence when Actionable, and the zero
// id for a projection, which is not stored.
type UpcomingEntry struct {
	Occurrence store.NowOccurrence
	// Actionable is true for the task's open occurrence: the one that can be
	// completed or discarded early.
	Actionable bool
	// Deadline is true when the date is a one-off task's deadline.
	Deadline bool
}

// GetUpcoming returns what is planned from tomorrow to UpcomingDays days
// after today, in the household's time zone, grouped by date. The household
// is brought up to date first, as for GetNow.
//
// Per task, with its open occurrence open: the dates the engine projects in
// the window (schedule.Project: a one-off's date, a repeats-after-completion
// task's next date, every rule date of a calendar task up to its end date).
// The one equal to open's date is the open occurrence itself; every other is
// a projection. An open occurrence dated today or earlier is on Now, not in
// the window, so a calendar task with one has projections only.
func (s *TaskService) GetUpcoming(ctx context.Context) (Upcoming, error) {
	if _, ok := auth.From(ctx); !ok {
		return Upcoming{}, errNotSignedIn
	}
	today, loc, open, err := s.readCurrent(ctx, nil)
	if err != nil {
		return Upcoming{}, err
	}
	up := Upcoming{Today: today, From: today.AddDays(1), To: today.AddDays(UpcomingDays), Tasks: []store.NowOccurrence{}, Days: []UpcomingDay{}}
	var entries []UpcomingEntry
	for _, o := range open {
		task := engineTask(o.Task)
		dates, err := schedule.Project(task, &schedule.Occurrence{Due: o.Due}, up.From, up.To, 0)
		if err != nil {
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "task left out of Upcoming: its dates cannot be worked out",
				slog.String(observability.KeyTaskID, o.Task.ID.String()), observability.Err(err))
			continue
		}
		if len(dates) > 0 {
			up.Tasks = append(up.Tasks, o)
		}
		deadline := task.Schedule.Kind == schedule.OneOffKind && task.Schedule.OneOff.Mode == schedule.Deadline
		for _, d := range dates {
			e := UpcomingEntry{Occurrence: o, Deadline: deadline}
			e.Occurrence.Due = d
			if d == o.Due {
				e.Actionable = true
			} else {
				e.Occurrence.ID = [16]byte{}
			}
			entries = append(entries, e)
		}
	}
	slices.SortFunc(up.Tasks, byCreation)
	// The order Now uses: the date, then the moment each is due, then the
	// older task.
	order := newDueOrder(loc)
	slices.SortFunc(entries, func(a, b UpcomingEntry) int { return order.compare(a.Occurrence, b.Occurrence) })
	for _, e := range entries {
		if n := len(up.Days); n == 0 || up.Days[n-1].Date != e.Occurrence.Due {
			up.Days = append(up.Days, UpcomingDay{Date: e.Occurrence.Due})
		}
		last := &up.Days[len(up.Days)-1]
		last.Entries = append(last.Entries, e)
	}
	return up, nil
}
