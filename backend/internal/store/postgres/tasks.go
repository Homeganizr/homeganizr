package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// Constraints of 00006_tasks.sql the repositories turn into store errors.
const (
	tasksAssigneeFkey     = "tasks_assignee_fkey"
	tasksRoomFkey         = "tasks_room_fkey"
	occurrencesOneOpenKey = "occurrences_one_open_key"
)

// errUnstorableSchedule is a schedule this version cannot store: only
// one-off and repeats-after-completion schedules have columns yet.
var errUnstorableSchedule = errors.New("only one-off and repeats-after-completion schedules can be stored")

// errUnknownStoredValue is a value in a row that this version does not know.
var errUnknownStoredValue = errors.New("unknown value in a stored row")

// TaskRepository stores the tasks of the transaction's household. It takes
// its queries from the household transaction in the context (Transactor.Do).
type TaskRepository struct {
	// lockWait is how long Lock waits for the household's lock.
	lockWait time.Duration
}

// tasksLockWait is how long a change that adds an open task waits for its
// turn. The changes are a few short statements, so a wait this long means a
// pile-up, and the request gives up rather than hold a connection.
const tasksLockWait = 2 * time.Second

func NewTaskRepository() *TaskRepository { return &TaskRepository{lockWait: tasksLockWait} }

func (r *TaskRepository) Lock(ctx context.Context) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	return boundedLock(ctx, q, r.lockWait, store.ErrTasksBusy, func() error { return q.LockTasks(ctx, household.String()) })
}

func (r *TaskRepository) CountOpen(ctx context.Context) (int, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountOpenOccurrences(ctx, household)
	return int(n), err
}

func (r *TaskRepository) Create(ctx context.Context, id uuid.UUID, f store.TaskFields, at time.Time) (store.Task, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Task{}, err
	}
	cols, err := scheduleToColumns(f.Schedule)
	if err != nil {
		return store.Task{}, err
	}
	row, err := q.CreateTask(ctx, gen.CreateTaskParams{
		ID: id, HouseholdID: household, Title: f.Title, Notes: optionalText(f.Notes),
		ScheduleKind: cols.kind, OneOffMode: cols.mode, OneOffDate: cols.date,
		AfterCompletionEvery: cols.every, AfterCompletionUnit: cols.unit, AfterCompletionFirstDue: cols.firstDue, ScheduleEnd: cols.end,
		AssigneeID: f.AssigneeID, RoomID: f.RoomID, At: at,
	})
	if err != nil {
		return store.Task{}, taskReference(err)
	}
	return taskFromRow(row)
}

func (r *TaskRepository) Get(ctx context.Context, id uuid.UUID) (store.Task, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Task{}, err
	}
	row, err := q.GetTask(ctx, gen.GetTaskParams{HouseholdID: household, ID: id})
	if err != nil {
		return store.Task{}, notFound(err)
	}
	return taskFromRow(row)
}

func (r *TaskRepository) GetForUpdate(ctx context.Context, id uuid.UUID) (store.Task, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Task{}, err
	}
	row, err := q.GetTaskForUpdate(ctx, gen.GetTaskForUpdateParams{HouseholdID: household, ID: id})
	if err != nil {
		return store.Task{}, notFound(err)
	}
	return taskFromRow(row)
}

func (r *TaskRepository) Update(ctx context.Context, id uuid.UUID, f store.TaskFields, at time.Time) (store.Task, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Task{}, err
	}
	cols, err := scheduleToColumns(f.Schedule)
	if err != nil {
		return store.Task{}, err
	}
	row, err := q.UpdateTask(ctx, gen.UpdateTaskParams{
		HouseholdID: household, ID: id, Title: f.Title, Notes: optionalText(f.Notes),
		ScheduleKind: cols.kind, OneOffMode: cols.mode, OneOffDate: cols.date,
		AfterCompletionEvery: cols.every, AfterCompletionUnit: cols.unit, AfterCompletionFirstDue: cols.firstDue, ScheduleEnd: cols.end,
		AssigneeID: f.AssigneeID, RoomID: f.RoomID, At: at,
	})
	if err != nil {
		return store.Task{}, notFound(taskReference(err))
	}
	return taskFromRow(row)
}

// taskReference maps a task's reference to a member or room the household
// does not have.
func taskReference(err error) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23503" { // foreign_key_violation
		switch pgErr.ConstraintName {
		case tasksAssigneeFkey:
			return store.ErrMemberNotFound
		case tasksRoomFkey:
			return store.ErrRoomNotFound
		}
	}
	return err
}

// OccurrenceRepository stores the occurrences of the transaction's
// household. It takes its queries from the household transaction in the
// context (Transactor.Do).
type OccurrenceRepository struct{}

func NewOccurrenceRepository() *OccurrenceRepository { return &OccurrenceRepository{} }

func (r *OccurrenceRepository) Open(ctx context.Context, id, taskID uuid.UUID, due schedule.Date, at time.Time) (store.Occurrence, error) {
	return r.open(ctx, id, taskID, nil, due, at)
}

func (r *OccurrenceRepository) OpenNext(ctx context.Context, id, taskID, follows uuid.UUID, due schedule.Date, at time.Time) (store.Occurrence, error) {
	return r.open(ctx, id, taskID, &follows, due, at)
}

func (r *OccurrenceRepository) open(ctx context.Context, id, taskID uuid.UUID, follows *uuid.UUID, due schedule.Date, at time.Time) (store.Occurrence, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Occurrence{}, err
	}
	row, err := q.OpenOccurrence(ctx, gen.OpenOccurrenceParams{ID: id, HouseholdID: household, TaskID: taskID, Due: dateToPG(due), FollowsID: follows, At: at})
	if uniqueViolation(err, occurrencesOneOpenKey) {
		return store.Occurrence{}, store.ErrOpenOccurrenceExists
	}
	if err != nil {
		return store.Occurrence{}, err
	}
	return occurrenceFromRow(row)
}

func (r *OccurrenceRepository) Get(ctx context.Context, id uuid.UUID) (store.Occurrence, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Occurrence{}, err
	}
	row, err := q.GetOccurrence(ctx, gen.GetOccurrenceParams{HouseholdID: household, ID: id})
	if err != nil {
		return store.Occurrence{}, notFound(err)
	}
	return occurrenceFromRow(row)
}

func (r *OccurrenceRepository) GetOpen(ctx context.Context, taskID uuid.UUID) (store.Occurrence, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Occurrence{}, err
	}
	row, err := q.GetOpenOccurrence(ctx, gen.GetOpenOccurrenceParams{HouseholdID: household, TaskID: taskID})
	if err != nil {
		return store.Occurrence{}, notFound(err)
	}
	return occurrenceFromRow(row)
}

func (r *OccurrenceRepository) Following(ctx context.Context, id uuid.UUID) (store.Occurrence, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Occurrence{}, err
	}
	row, err := q.GetFollowingOccurrence(ctx, gen.GetFollowingOccurrenceParams{HouseholdID: household, FollowsID: &id})
	if err != nil {
		return store.Occurrence{}, notFound(err)
	}
	return occurrenceFromRow(row)
}

func (r *OccurrenceRepository) DeleteNext(ctx context.Context, id uuid.UUID) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	n, err := q.DeleteFollowingOccurrence(ctx, gen.DeleteFollowingOccurrenceParams{HouseholdID: household, ID: id})
	if err != nil {
		return err
	}
	if n == 0 {
		return store.ErrOccurrenceNotOpen
	}
	return nil
}

func (r *OccurrenceRepository) Latest(ctx context.Context, taskID uuid.UUID) (store.Occurrence, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return store.Occurrence{}, err
	}
	row, err := q.GetLatestOccurrence(ctx, gen.GetLatestOccurrenceParams{HouseholdID: household, TaskID: taskID})
	if err != nil {
		return store.Occurrence{}, notFound(err)
	}
	return occurrenceFromRow(row)
}

func (r *OccurrenceRepository) Close(ctx context.Context, id uuid.UUID, a store.Action) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	state, err := stateToColumn(a.State)
	if err != nil {
		return err
	}
	if a.State == schedule.Open {
		return fmt.Errorf("%w: closing an occurrence as open", schedule.ErrInvalidTransition)
	}
	at := a.At
	n, err := q.CloseOccurrence(ctx, gen.CloseOccurrenceParams{
		State: state, ActedOn: dateToPG(a.On), ActedBy: a.By, ActedAt: &at, HouseholdID: household, ID: id,
	})
	if err != nil {
		return err
	}
	if n == 0 {
		return store.ErrOccurrenceNotOpen
	}
	return nil
}

func (r *OccurrenceRepository) Reopen(ctx context.Context, id uuid.UUID) error {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return err
	}
	n, err := q.ReopenOccurrence(ctx, gen.ReopenOccurrenceParams{HouseholdID: household, ID: id})
	if uniqueViolation(err, occurrencesOneOpenKey) {
		return store.ErrOpenOccurrenceExists
	}
	if err != nil {
		return err
	}
	if n == 0 {
		return store.ErrOccurrenceNotOpen
	}
	return nil
}

func (r *OccurrenceRepository) ListOpen(ctx context.Context) ([]store.NowOccurrence, error) {
	q, household, err := householdQueries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListOpenOccurrences(ctx, household)
	if err != nil {
		return nil, err
	}
	out := make([]store.NowOccurrence, 0, len(rows))
	for _, row := range rows {
		task, err := taskFromRow(gen.Task{
			ID: row.TaskID, HouseholdID: household, Title: row.Title,
			ScheduleKind: row.ScheduleKind, OneOffMode: row.OneOffMode, OneOffDate: row.OneOffDate,
			AfterCompletionEvery: row.AfterCompletionEvery, AfterCompletionUnit: row.AfterCompletionUnit,
			AfterCompletionFirstDue: row.AfterCompletionFirstDue, ScheduleEnd: row.ScheduleEnd,
			AssigneeID: row.AssigneeID, RoomID: row.RoomID, CreatedAt: row.TaskCreatedAt, UpdatedAt: row.TaskUpdatedAt,
		})
		if err != nil {
			return nil, err
		}
		due, err := dateFromPG(row.Due)
		if err != nil {
			return nil, err
		}
		o := store.NowOccurrence{ID: row.OccurrenceID, Due: due, Task: task}
		if row.AssigneeID != nil && row.AssigneeName != nil && row.AssigneeColour != nil {
			o.Assignee = &store.Member{ID: *row.AssigneeID, HouseholdID: household, Name: *row.AssigneeName, Colour: *row.AssigneeColour}
		}
		if row.RoomID != nil && row.RoomName != nil {
			o.Room = &store.Room{ID: *row.RoomID, HouseholdID: household, Name: *row.RoomName}
		}
		out = append(out, o)
	}
	return out, nil
}

// scheduleColumns is a schedule as the tasks table stores it: the kind,
// and the columns of that kind; the others are NULL.
type scheduleColumns struct {
	kind     string
	mode     *string
	date     pgtype.Date
	every    *int32
	unit     *string
	firstDue pgtype.Date
	end      pgtype.Date
}

// The stored values of schedule_kind, one_off_mode and after_completion_unit.
const (
	kindOneOff          = "one_off"
	kindAfterCompletion = "after_completion"
	modeScheduledDay    = "scheduled_day"
	modeDeadline        = "deadline"
	modeNoDate          = "no_date"
)

// unitColumns are the stored values of an interval's unit.
var unitColumns = map[schedule.Unit]string{
	schedule.Days:   "days",
	schedule.Weeks:  "weeks",
	schedule.Months: "months",
	schedule.Years:  "years",
}

func scheduleToColumns(s schedule.Schedule) (scheduleColumns, error) {
	switch s.Kind {
	case schedule.OneOffKind:
		var mode string
		switch s.OneOff.Mode {
		case schedule.ScheduledDay:
			mode = modeScheduledDay
		case schedule.Deadline:
			mode = modeDeadline
		case schedule.NoDate:
			mode = modeNoDate
		default:
			return scheduleColumns{}, errUnstorableSchedule
		}
		return scheduleColumns{kind: kindOneOff, mode: &mode, date: dateToPG(s.OneOff.Date)}, nil
	case schedule.AfterCompletionKind:
		a := s.AfterCompletion
		unit, ok := unitColumns[a.Interval.Unit]
		if !ok || a.Interval.Every < 1 || a.Interval.Every > schedule.MaxEvery {
			return scheduleColumns{}, errUnstorableSchedule
		}
		every := int32(a.Interval.Every) //nolint:gosec // G115: checked to be 1 to MaxEvery just above
		return scheduleColumns{
			kind: kindAfterCompletion, every: &every, unit: &unit, firstDue: dateToPG(a.FirstDue), end: dateToPG(a.End),
		}, nil
	}
	return scheduleColumns{}, errUnstorableSchedule
}

func scheduleFromColumns(c scheduleColumns) (schedule.Schedule, error) {
	switch c.kind {
	case kindOneOff:
		return oneOffFromColumns(c.mode, c.date)
	case kindAfterCompletion:
		if c.every == nil || c.unit == nil {
			return schedule.Schedule{}, errUnknownStoredValue
		}
		var unit schedule.Unit
		for u, v := range unitColumns {
			if v == *c.unit {
				unit = u
			}
		}
		if unit == 0 {
			return schedule.Schedule{}, errUnknownStoredValue
		}
		first, err := dateFromPG(c.firstDue)
		if err != nil {
			return schedule.Schedule{}, err
		}
		end, err := dateFromPG(c.end)
		if err != nil {
			return schedule.Schedule{}, err
		}
		return schedule.Schedule{Kind: schedule.AfterCompletionKind, AfterCompletion: schedule.AfterCompletion{
			Interval: schedule.Interval{Every: int(*c.every), Unit: unit}, FirstDue: first, End: end,
		}}, nil
	}
	return schedule.Schedule{}, errUnknownStoredValue
}

func oneOffFromColumns(mode *string, date pgtype.Date) (schedule.Schedule, error) {
	if mode == nil {
		return schedule.Schedule{}, errUnknownStoredValue
	}
	d, err := dateFromPG(date)
	if err != nil {
		return schedule.Schedule{}, err
	}
	var m schedule.OneOffMode
	switch *mode {
	case modeScheduledDay:
		m = schedule.ScheduledDay
	case modeDeadline:
		m = schedule.Deadline
	case modeNoDate:
		m = schedule.NoDate
	default:
		return schedule.Schedule{}, errUnknownStoredValue
	}
	return schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: m, Date: d}}, nil
}

func taskFromRow(row gen.Task) (store.Task, error) {
	s, err := scheduleFromColumns(scheduleColumns{
		kind: row.ScheduleKind, mode: row.OneOffMode, date: row.OneOffDate,
		every: row.AfterCompletionEvery, unit: row.AfterCompletionUnit, firstDue: row.AfterCompletionFirstDue, end: row.ScheduleEnd,
	})
	if err != nil {
		return store.Task{}, err
	}
	t := store.Task{
		ID: row.ID, HouseholdID: row.HouseholdID, Title: row.Title, Schedule: s,
		AssigneeID: row.AssigneeID, RoomID: row.RoomID, CreatedAt: row.CreatedAt, UpdatedAt: row.UpdatedAt,
	}
	if row.Notes != nil {
		t.Notes = *row.Notes
	}
	return t, nil
}

// The stored values of an occurrence's state.
var stateColumns = map[schedule.State]string{
	schedule.Open:       "open",
	schedule.Done:       "done",
	schedule.Discarded:  "discarded",
	schedule.Expired:    "expired",
	schedule.Superseded: "superseded",
}

func stateToColumn(s schedule.State) (string, error) {
	if c, ok := stateColumns[s]; ok {
		return c, nil
	}
	return "", errUnknownStoredValue
}

func stateFromColumn(c string) (schedule.State, error) {
	for s, v := range stateColumns {
		if v == c {
			return s, nil
		}
	}
	return 0, errUnknownStoredValue
}

func occurrenceFromRow(row gen.Occurrence) (store.Occurrence, error) {
	state, err := stateFromColumn(row.State)
	if err != nil {
		return store.Occurrence{}, err
	}
	due, err := dateFromPG(row.Due)
	if err != nil {
		return store.Occurrence{}, err
	}
	on, err := dateFromPG(row.ActedOn)
	if err != nil {
		return store.Occurrence{}, err
	}
	o := store.Occurrence{
		ID: row.ID, HouseholdID: row.HouseholdID, TaskID: row.TaskID, State: state,
		Due: due, ActedOn: on, ActedBy: row.ActedBy, FollowsID: row.FollowsID, CreatedAt: row.CreatedAt,
	}
	if row.ActedAt != nil {
		o.ActedAt = *row.ActedAt
	}
	return o, nil
}

// optionalText is NULL for "".
func optionalText(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

// dateToPG is NULL for the zero date.
func dateToPG(d schedule.Date) pgtype.Date {
	if d.IsZero() {
		return pgtype.Date{}
	}
	return pgtype.Date{Time: time.Date(d.Year, d.Month, d.Day, 0, 0, 0, 0, time.UTC), Valid: true}
}

// dateFromPG is the zero date for NULL. An infinite date is not a day.
func dateFromPG(d pgtype.Date) (schedule.Date, error) {
	if !d.Valid {
		return schedule.Date{}, nil
	}
	if d.InfinityModifier != pgtype.Finite {
		return schedule.Date{}, errUnknownStoredValue
	}
	return schedule.Date{Year: d.Time.Year(), Month: d.Time.Month(), Day: d.Time.Day()}, nil
}
