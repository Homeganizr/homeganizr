package postgres

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/store"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres/gen"
)

// Constraints the repositories turn into store errors.
const (
	tasksAssigneeFkey     = "tasks_assignee_id_fkey"
	occurrencesOneOpenKey = "occurrences_one_open_key"
)

// errUnstorableSchedule is a schedule or a miss policy that has no stored
// form: one the engine would refuse.
var errUnstorableSchedule = errors.New("the schedule or the miss policy has no stored form")

// errTooManyRecorded is a batch of missed occurrences longer than
// store.MaxRecorded, which the engine never produces.
var errTooManyRecorded = errors.New("too many occurrences to record at once")

// errUndatedRecord is a missed occurrence without its date or the day it
// ended: only dated occurrences are missed.
var errUndatedRecord = errors.New("a missed occurrence has no date")

// errUnknownStoredValue is a value in a row that this version does not know.
var errUnknownStoredValue = errors.New("unknown value in a stored row")

// TaskRepository stores the tasks.
type TaskRepository struct {
	// lockWait is how long Lock waits for its turn.
	lockWait time.Duration
}

// tasksLockWait is how long a change that adds an open task waits for its
// turn. The changes are a few short statements, so a wait this long means a
// pile-up, and the request gives up rather than hold a connection.
const tasksLockWait = 2 * time.Second

func NewTaskRepository() *TaskRepository { return &TaskRepository{lockWait: tasksLockWait} }

func (r *TaskRepository) Lock(ctx context.Context) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return boundedLock(ctx, q, r.lockWait, store.ErrTasksBusy, func() error { return q.LockTasks(ctx) })
}

func (r *TaskRepository) CountOpen(ctx context.Context) (int, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountOpenOccurrences(ctx)
	return int(n), err
}

func (r *TaskRepository) CountPaused(ctx context.Context) (int, error) {
	q, err := queries(ctx)
	if err != nil {
		return 0, err
	}
	n, err := q.CountPausedTasks(ctx)
	return int(n), err
}

func (r *TaskRepository) Create(ctx context.Context, id uuid.UUID, f store.TaskFields, at time.Time) (store.Task, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Task{}, err
	}
	cols, err := scheduleToColumns(f.Schedule)
	if err != nil {
		return store.Task{}, err
	}
	policy, err := policyToColumn(f.Policy, f.Schedule.Kind)
	if err != nil {
		return store.Task{}, err
	}
	c := cols.calendar
	row, err := q.CreateTask(ctx, gen.CreateTaskParams{
		ID: id, Title: f.Title, Notes: optionalText(f.Notes),
		ScheduleKind: cols.kind, OneOffMode: cols.mode, OneOffDate: cols.date,
		AfterCompletionEvery: cols.every, AfterCompletionUnit: cols.unit, AfterCompletionFirstDue: cols.firstDue, ScheduleEnd: cols.end,
		CalendarPattern: c.pattern, CalendarEvery: c.every, CalendarUnit: c.unit, CalendarWeekdays: c.weekdays,
		CalendarDayOfMonth: c.dayOfMonth, CalendarOrdinal: c.ordinal, CalendarWeekday: c.weekday, CalendarFrom: c.from,
		MissPolicy: policy, TimeOfDay: timeOfDayToPG(f.TimeOfDay), AssigneeID: f.AssigneeID, At: at,
	})
	if err != nil {
		return store.Task{}, taskReference(err)
	}
	return taskFromRow(row)
}

func (r *TaskRepository) Get(ctx context.Context, id uuid.UUID) (store.Task, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Task{}, err
	}
	row, err := q.GetTask(ctx, id)
	if err != nil {
		return store.Task{}, notFound(err)
	}
	return wholeTask(ctx, q, row)
}

func (r *TaskRepository) GetForUpdate(ctx context.Context, id uuid.UUID) (store.Task, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Task{}, err
	}
	row, err := q.GetTaskForUpdate(ctx, id)
	if err != nil {
		return store.Task{}, notFound(err)
	}
	return taskFromRow(row)
}

func (r *TaskRepository) Update(ctx context.Context, id uuid.UUID, f store.TaskFields, at time.Time) (store.Task, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Task{}, err
	}
	cols, err := scheduleToColumns(f.Schedule)
	if err != nil {
		return store.Task{}, err
	}
	policy, err := policyToColumn(f.Policy, f.Schedule.Kind)
	if err != nil {
		return store.Task{}, err
	}
	c := cols.calendar
	row, err := q.UpdateTask(ctx, gen.UpdateTaskParams{
		ID: id, Title: f.Title, Notes: optionalText(f.Notes),
		ScheduleKind: cols.kind, OneOffMode: cols.mode, OneOffDate: cols.date,
		AfterCompletionEvery: cols.every, AfterCompletionUnit: cols.unit, AfterCompletionFirstDue: cols.firstDue, ScheduleEnd: cols.end,
		CalendarPattern: c.pattern, CalendarEvery: c.every, CalendarUnit: c.unit, CalendarWeekdays: c.weekdays,
		CalendarDayOfMonth: c.dayOfMonth, CalendarOrdinal: c.ordinal, CalendarWeekday: c.weekday, CalendarFrom: c.from,
		MissPolicy: policy, TimeOfDay: timeOfDayToPG(f.TimeOfDay), AssigneeID: f.AssigneeID, At: at,
	})
	if err != nil {
		return store.Task{}, notFound(taskReference(err))
	}
	return taskFromRow(row)
}

func (r *TaskRepository) Pause(ctx context.Context, id uuid.UUID, at time.Time) (store.Task, error) {
	return r.setPaused(ctx, id, &at)
}

func (r *TaskRepository) Resume(ctx context.Context, id uuid.UUID) (store.Task, error) {
	return r.setPaused(ctx, id, nil)
}

func (r *TaskRepository) setPaused(ctx context.Context, id uuid.UUID, at *time.Time) (store.Task, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Task{}, err
	}
	row, err := q.SetTaskPaused(ctx, gen.SetTaskPausedParams{PausedAt: at, ID: id})
	if err != nil {
		return store.Task{}, notFound(err)
	}
	return wholeTask(ctx, q, row)
}

func (r *TaskRepository) Delete(ctx context.Context, id, by uuid.UUID, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if err := changedOne(q.DeleteTask(ctx, gen.DeleteTaskParams{At: &at, DeletedBy: &by, ID: id})); err != nil {
		return err
	}
	if err := q.UnlinkTaskPlaces(ctx, gen.UnlinkTaskPlacesParams{TaskID: id, Actor: by, At: at, Kept: []uuid.UUID{}}); err != nil {
		return err
	}
	if err := q.RemoveTaskSteps(ctx, gen.RemoveTaskStepsParams{TaskID: id, Actor: by, At: at, Kept: []uuid.UUID{}}); err != nil {
		return err
	}
	return q.UnlinkTaskItems(ctx, gen.UnlinkTaskItemsParams{TaskID: id, Actor: by, At: at, Kept: []uuid.UUID{}})
}

func (r *TaskRepository) PlacesOf(ctx context.Context, id uuid.UUID) ([]store.TaskPlace, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	return placesOfTask(ctx, q, id)
}

func (r *TaskRepository) SetPlaces(ctx context.Context, id uuid.UUID, places []uuid.UUID, by uuid.UUID, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if len(places) == 0 {
		return q.UnlinkTaskPlaces(ctx, gen.UnlinkTaskPlacesParams{TaskID: id, Actor: by, At: at, Kept: []uuid.UUID{}})
	}
	held, err := q.HoldPlacesToName(ctx, places)
	if err != nil {
		return err
	}
	if len(held) != len(places) {
		return store.ErrTaskPlaceNotFound
	}
	if err := q.UnlinkTaskPlaces(ctx, gen.UnlinkTaskPlacesParams{TaskID: id, Actor: by, At: at, Kept: places}); err != nil {
		return err
	}
	links, err := linkIDs(len(places))
	if err != nil {
		return err
	}
	return q.LinkTaskPlaces(ctx, gen.LinkTaskPlacesParams{TaskID: id, At: at, Ids: links, PlaceIds: places})
}

func (r *TaskRepository) StepsOf(ctx context.Context, id uuid.UUID) ([]store.TaskStep, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	steps, err := stepsOfTasks(ctx, q, []uuid.UUID{id})
	return steps[id], err
}

func (r *TaskRepository) SetSteps(ctx context.Context, id uuid.UUID, steps []store.TaskStep, by uuid.UUID, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	ids, texts := make([]uuid.UUID, len(steps)), make([]string, len(steps))
	for i, step := range steps {
		ids[i], texts[i] = step.ID, step.Text
	}
	if err := q.RemoveTaskSteps(ctx, gen.RemoveTaskStepsParams{TaskID: id, Actor: by, At: at, Kept: ids}); err != nil {
		return err
	}
	if len(steps) == 0 {
		return nil
	}
	put, err := q.PutTaskSteps(ctx, gen.PutTaskStepsParams{TaskID: id, At: at, Ids: ids, Texts: texts})
	if err != nil {
		return err
	}
	if int(put) != len(steps) {
		return store.ErrTaskStepNotFound
	}
	return nil
}

// linkIDs makes the ids of n new links of a task.
func linkIDs(n int) ([]uuid.UUID, error) {
	ids := make([]uuid.UUID, n)
	for i := range ids {
		var err error
		if ids[i], err = uuid.NewV7(); err != nil {
			return nil, fmt.Errorf("id of a task's link: %w", err)
		}
	}
	return ids, nil
}

func (r *TaskRepository) SetItems(ctx context.Context, id uuid.UUID, items []uuid.UUID, by uuid.UUID, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if len(items) == 0 {
		return q.UnlinkTaskItems(ctx, gen.UnlinkTaskItemsParams{TaskID: id, Actor: by, At: at, Kept: []uuid.UUID{}})
	}
	held, err := q.HoldItemsToName(ctx, items)
	if err != nil {
		return err
	}
	if len(held) != len(items) {
		return store.ErrTaskItemNotFound
	}
	if err := q.UnlinkTaskItems(ctx, gen.UnlinkTaskItemsParams{TaskID: id, Actor: by, At: at, Kept: items}); err != nil {
		return err
	}
	links, err := linkIDs(len(items))
	if err != nil {
		return err
	}
	return q.LinkTaskItems(ctx, gen.LinkTaskItemsParams{TaskID: id, At: at, Ids: links, ItemIds: items})
}

func (r *TaskRepository) ListNaming(ctx context.Context, item uuid.UUID) ([]uuid.UUID, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	return q.ListTasksNamingItem(ctx, item)
}

func (r *TaskRepository) ListPaused(ctx context.Context) ([]store.ListedTask, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListPausedTasks(ctx)
	if err != nil {
		return nil, err
	}
	out := make([]store.ListedTask, 0, len(rows))
	for _, row := range rows {
		// The same columns as a row of ListOpenOccurrences, without the
		// occurrence.
		l, err := listedTask(gen.ListOpenOccurrencesRow{
			TaskID: row.TaskID, Title: row.Title,
			ScheduleKind: row.ScheduleKind, OneOffMode: row.OneOffMode, OneOffDate: row.OneOffDate,
			AfterCompletionEvery: row.AfterCompletionEvery, AfterCompletionUnit: row.AfterCompletionUnit,
			AfterCompletionFirstDue: row.AfterCompletionFirstDue, ScheduleEnd: row.ScheduleEnd,
			CalendarPattern: row.CalendarPattern, CalendarEvery: row.CalendarEvery, CalendarUnit: row.CalendarUnit,
			CalendarWeekdays: row.CalendarWeekdays, CalendarDayOfMonth: row.CalendarDayOfMonth, CalendarOrdinal: row.CalendarOrdinal,
			CalendarWeekday: row.CalendarWeekday, CalendarFrom: row.CalendarFrom, MissPolicy: row.MissPolicy, TimeOfDay: row.TimeOfDay,
			AssigneeID: row.AssigneeID, TaskCreatedAt: row.TaskCreatedAt, TaskUpdatedAt: row.TaskUpdatedAt,
			AssigneeName: row.AssigneeName, AssigneeColour: row.AssigneeColour, PlaceIds: row.PlaceIds,
		})
		if err != nil {
			return nil, err
		}
		l.Task.Paused = true
		out = append(out, l)
	}
	ids := make([]uuid.UUID, len(out))
	for i, l := range out {
		ids[i] = l.Task.ID
	}
	steps, err := stepsOfTasks(ctx, q, ids)
	if err != nil {
		return nil, err
	}
	for i := range out {
		out[i].Task.Steps = steps[out[i].Task.ID]
	}
	if !slices.ContainsFunc(rows, func(row gen.ListPausedTasksRow) bool { return len(row.PlaceIds) > 0 }) {
		return out, nil
	}
	places, err := placesOf(ctx, q)
	if err != nil {
		return nil, err
	}
	for i, row := range rows {
		out[i].Task.Places = placed(row.PlaceIds, places)
	}
	return out, nil
}

// wholeTask is the task of a row, with its places and its steps.
func wholeTask(ctx context.Context, q *gen.Queries, row gen.Task) (store.Task, error) {
	t, err := taskFromRow(row)
	if err != nil {
		return store.Task{}, err
	}
	if t.Places, err = placesOfTask(ctx, q, t.ID); err != nil {
		return store.Task{}, err
	}
	steps, err := stepsOfTasks(ctx, q, []uuid.UUID{t.ID})
	t.Steps = steps[t.ID]
	return t, err
}

// stepsOfTasks gives the steps of each of the tasks that has some, in their
// order.
func stepsOfTasks(ctx context.Context, q *gen.Queries, ids []uuid.UUID) (map[uuid.UUID][]store.TaskStep, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	rows, err := q.ListStepsOfTasks(ctx, ids)
	if err != nil {
		return nil, fmt.Errorf("the steps of tasks: %w", err)
	}
	steps := make(map[uuid.UUID][]store.TaskStep)
	for _, row := range rows {
		steps[row.TaskID] = append(steps[row.TaskID], store.TaskStep{ID: row.ID, Text: row.Text, Ticked: row.Ticked})
	}
	return steps, nil
}

func placesOfTask(ctx context.Context, q *gen.Queries, id uuid.UUID) ([]store.TaskPlace, error) {
	rows, err := q.ListPlacesOfTask(ctx, id)
	if err != nil {
		return nil, fmt.Errorf("the places of a task: %w", err)
	}
	places := make([]store.TaskPlace, len(rows))
	for i, row := range rows {
		places[i] = store.TaskPlace{ID: row.PlaceID, Name: row.Name, RoomID: row.RoomID}
	}
	return places, nil
}

// placesOf gives each current place, Home excepted, with the room it is in.
func placesOf(ctx context.Context, q *gen.Queries) (map[uuid.UUID]store.TaskPlace, error) {
	rows, err := q.PlaceTree(ctx)
	if err != nil {
		return nil, fmt.Errorf("the places of the listed tasks: %w", err)
	}
	inside := make(map[uuid.UUID][]gen.PlaceTreeRow, len(rows))
	var home uuid.UUID
	for _, p := range rows {
		if p.ParentID == nil {
			home = p.ID
			continue
		}
		inside[*p.ParentID] = append(inside[*p.ParentID], p)
	}
	places := make(map[uuid.UUID]store.TaskPlace, len(rows))
	var fill func(rows []gen.PlaceTreeRow, room uuid.UUID)
	fill = func(rows []gen.PlaceTreeRow, room uuid.UUID) {
		for _, p := range rows {
			places[p.ID] = store.TaskPlace{ID: p.ID, Name: p.Name, RoomID: room}
			fill(inside[p.ID], room)
		}
	}
	for _, p := range inside[home] {
		fill([]gen.PlaceTreeRow{p}, p.ID)
	}
	return places, nil
}

// placed is the places of a task, by their ids in their order. One that is
// not there was deleted after the task was read.
func placed(ids []uuid.UUID, places map[uuid.UUID]store.TaskPlace) []store.TaskPlace {
	var out []store.TaskPlace
	for _, id := range ids {
		if p, ok := places[id]; ok {
			out = append(out, p)
		}
	}
	return out
}

// taskReference maps a task's reference to a member that is not there.
func taskReference(err error) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23503" { // foreign_key_violation
		switch pgErr.ConstraintName {
		case tasksAssigneeFkey:
			return store.ErrMemberNotFound
		}
	}
	return err
}

// OccurrenceRepository stores the occurrences.
type OccurrenceRepository struct{}

func NewOccurrenceRepository() *OccurrenceRepository { return &OccurrenceRepository{} }

func (r *OccurrenceRepository) Open(ctx context.Context, id, taskID uuid.UUID, due schedule.Date, at time.Time) (store.Occurrence, error) {
	return r.open(ctx, id, taskID, nil, due, at)
}

func (r *OccurrenceRepository) OpenNext(ctx context.Context, id, taskID, follows uuid.UUID, due schedule.Date, at time.Time) (store.Occurrence, error) {
	return r.open(ctx, id, taskID, &follows, due, at)
}

func (r *OccurrenceRepository) open(ctx context.Context, id, taskID uuid.UUID, follows *uuid.UUID, due schedule.Date, at time.Time) (store.Occurrence, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Occurrence{}, err
	}
	row, err := q.OpenOccurrence(ctx, gen.OpenOccurrenceParams{ID: id, TaskID: taskID, Due: dateToPG(due), FollowsID: follows, At: at})
	if uniqueViolation(err, occurrencesOneOpenKey) {
		return store.Occurrence{}, store.ErrOpenOccurrenceExists
	}
	if err != nil {
		return store.Occurrence{}, err
	}
	return occurrenceFromRow(row)
}

func (r *OccurrenceRepository) Get(ctx context.Context, id uuid.UUID) (store.Occurrence, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Occurrence{}, err
	}
	row, err := q.GetOccurrence(ctx, id)
	if err != nil {
		return store.Occurrence{}, notFound(err)
	}
	return occurrenceFromRow(row)
}

func (r *OccurrenceRepository) GetOpen(ctx context.Context, taskID uuid.UUID) (store.Occurrence, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Occurrence{}, err
	}
	row, err := q.GetOpenOccurrence(ctx, taskID)
	if err != nil {
		return store.Occurrence{}, notFound(err)
	}
	return occurrenceFromRow(row)
}

func (r *OccurrenceRepository) ListCompletions(ctx context.Context, taskID uuid.UUID) ([]store.TaskCompletion, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListTaskCompletions(ctx, taskID)
	if err != nil {
		return nil, err
	}
	out := make([]store.TaskCompletion, 0, len(rows))
	for _, row := range rows {
		on, err := dateFromPG(row.ActedOn)
		if err != nil {
			return nil, err
		}
		out = append(out, store.TaskCompletion{Date: on, MemberID: row.MemberID})
	}
	return out, nil
}

func (r *OccurrenceRepository) Following(ctx context.Context, id uuid.UUID) (store.Occurrence, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Occurrence{}, err
	}
	row, err := q.GetFollowingOccurrence(ctx, &id)
	if err != nil {
		return store.Occurrence{}, notFound(err)
	}
	return occurrenceFromRow(row)
}

func (r *OccurrenceRepository) DeleteNext(ctx context.Context, id uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	n, err := q.DeleteFollowingOccurrence(ctx, id)
	if err != nil {
		return err
	}
	if n == 0 {
		return store.ErrOccurrenceNotOpen
	}
	return nil
}

func (r *OccurrenceRepository) Latest(ctx context.Context, taskID uuid.UUID) (store.Occurrence, error) {
	q, err := queries(ctx)
	if err != nil {
		return store.Occurrence{}, err
	}
	row, err := q.GetLatestOccurrence(ctx, taskID)
	if err != nil {
		return store.Occurrence{}, notFound(err)
	}
	return occurrenceFromRow(row)
}

func (r *OccurrenceRepository) Record(ctx context.Context, taskID uuid.UUID, closed []store.ClosedOccurrence, at time.Time) error {
	if len(closed) == 0 {
		return nil
	}
	if len(closed) > store.MaxRecorded {
		return fmt.Errorf("%w: %d occurrences in one batch", errTooManyRecorded, len(closed))
	}
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	p := gen.RecordClosedOccurrencesParams{
		TaskID: taskID, At: at,
		Ids: make([]uuid.UUID, len(closed)), States: make([]string, len(closed)),
		Dues: make([]pgtype.Date, len(closed)), ActedOns: make([]pgtype.Date, len(closed)),
	}
	for i, c := range closed {
		if c.State != schedule.Expired && c.State != schedule.Superseded {
			return fmt.Errorf("%w: recording an occurrence nobody acted on as %s", schedule.ErrInvalidTransition, c.State)
		}
		if c.Due.IsZero() || c.On.IsZero() {
			return errUndatedRecord
		}
		state, err := stateToColumn(c.State)
		if err != nil {
			return err
		}
		p.Ids[i], p.States[i], p.Dues[i], p.ActedOns[i] = c.ID, state, dateToPG(c.Due), dateToPG(c.On)
	}
	return q.RecordClosedOccurrences(ctx, p)
}

func (r *OccurrenceRepository) Close(ctx context.Context, id uuid.UUID, a store.Action) error {
	q, err := queries(ctx)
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
		State: state, ActedOn: dateToPG(a.On), ActedBy: a.By, ActedAt: &at, ID: id,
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
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	n, err := q.ReopenOccurrence(ctx, id)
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

func (r *OccurrenceRepository) SetTicked(ctx context.Context, o store.Occurrence, step uuid.UUID, ticked bool, at time.Time) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	if !ticked {
		return q.UntickStep(ctx, gen.UntickStepParams{OccurrenceID: o.ID, StepID: step})
	}
	return q.TickStep(ctx, gen.TickStepParams{OccurrenceID: o.ID, StepID: step, TaskID: o.TaskID, At: at})
}

func (r *OccurrenceRepository) CopyTicks(ctx context.Context, from, to uuid.UUID) error {
	q, err := queries(ctx)
	if err != nil {
		return err
	}
	return q.CopyStepTicks(ctx, gen.CopyStepTicksParams{FromID: from, ToID: to})
}

func (r *OccurrenceRepository) ListOpen(ctx context.Context) ([]store.NowOccurrence, error) {
	q, err := queries(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := q.ListOpenOccurrences(ctx)
	if err != nil {
		return nil, err
	}
	out := make([]store.NowOccurrence, 0, len(rows))
	for _, row := range rows {
		l, err := listedTask(row)
		if err != nil {
			return nil, err
		}
		due, err := dateFromPG(row.Due)
		if err != nil {
			return nil, err
		}
		out = append(out, store.NowOccurrence{ID: row.OccurrenceID, Due: due, Task: l.Task, Assignee: l.Assignee})
	}
	ids := make([]uuid.UUID, len(out))
	for i, o := range out {
		ids[i] = o.Task.ID
	}
	steps, err := stepsOfTasks(ctx, q, ids)
	if err != nil {
		return nil, err
	}
	for i := range out {
		out[i].Task.Steps = steps[out[i].Task.ID]
	}
	if !slices.ContainsFunc(rows, func(row gen.ListOpenOccurrencesRow) bool { return len(row.PlaceIds) > 0 }) {
		return out, nil
	}
	places, err := placesOf(ctx, q)
	if err != nil {
		return nil, err
	}
	for i, row := range rows {
		out[i].Task.Places = placed(row.PlaceIds, places)
	}
	return out, nil
}

// listedTask is the task of a row that carries a task's columns (without its
// notes), with its member's name and colour. placed gives its places, and
// stepsOfTasks its steps.
func listedTask(row gen.ListOpenOccurrencesRow) (store.ListedTask, error) {
	task, err := taskFromRow(gen.Task{
		ID: row.TaskID, Title: row.Title,
		ScheduleKind: row.ScheduleKind, OneOffMode: row.OneOffMode, OneOffDate: row.OneOffDate,
		AfterCompletionEvery: row.AfterCompletionEvery, AfterCompletionUnit: row.AfterCompletionUnit,
		AfterCompletionFirstDue: row.AfterCompletionFirstDue, ScheduleEnd: row.ScheduleEnd,
		CalendarPattern: row.CalendarPattern, CalendarEvery: row.CalendarEvery, CalendarUnit: row.CalendarUnit,
		CalendarWeekdays: row.CalendarWeekdays, CalendarDayOfMonth: row.CalendarDayOfMonth, CalendarOrdinal: row.CalendarOrdinal,
		CalendarWeekday: row.CalendarWeekday, CalendarFrom: row.CalendarFrom, MissPolicy: row.MissPolicy, TimeOfDay: row.TimeOfDay,
		AssigneeID: row.AssigneeID, CreatedAt: row.TaskCreatedAt, UpdatedAt: row.TaskUpdatedAt,
	})
	if err != nil {
		return store.ListedTask{}, err
	}
	l := store.ListedTask{Task: task}
	if row.AssigneeID != nil && row.AssigneeName != nil && row.AssigneeColour != nil {
		l.Assignee = &store.Member{ID: *row.AssigneeID, Name: *row.AssigneeName, Colour: *row.AssigneeColour}
	}
	return l, nil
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
	calendar calendarColumns
}

// calendarColumns are a calendar rule's columns; all NULL for another kind.
type calendarColumns struct {
	pattern    *string
	every      *int32
	unit       *string
	weekdays   *int16 // a set of bits, Monday the lowest
	dayOfMonth *int16
	ordinal    *int16 // 1 to 4, or -1 for the last
	weekday    *string
	from       pgtype.Date
}

// The stored values of schedule_kind, one_off_mode and after_completion_unit.
const (
	kindOneOff          = "one_off"
	kindAfterCompletion = "after_completion"
	kindCalendar        = "calendar"
	modeScheduledDay    = "scheduled_day"
	modeDeadline        = "deadline"
	modeNoDate          = "no_date"
)

// patternColumns are the stored values of a calendar rule's pattern.
var patternColumns = map[schedule.Pattern]string{
	schedule.EveryInterval:  "interval",
	schedule.ChosenWeekdays: "weekdays",
	schedule.DayOfMonth:     "day_of_month",
	schedule.NthWeekday:     "nth_weekday",
}

// weekdayColumns are the stored values of a weekday.
var weekdayColumns = map[time.Weekday]string{
	time.Monday: "monday", time.Tuesday: "tuesday", time.Wednesday: "wednesday", time.Thursday: "thursday",
	time.Friday: "friday", time.Saturday: "saturday", time.Sunday: "sunday",
}

// policyColumns are the stored values of a miss policy.
var policyColumns = map[schedule.MissPolicy]string{
	schedule.AutoDiscard:       "auto_discard",
	schedule.StaysUntilHandled: "stays_until_handled",
}

// policyToColumn is the stored value of a task's miss policy; the zero
// policy is the default of the schedule's kind.
func policyToColumn(p schedule.MissPolicy, kind schedule.Kind) (string, error) {
	if p == 0 {
		p = schedule.DefaultMissPolicy(kind)
	}
	if c, ok := policyColumns[p]; ok {
		return c, nil
	}
	return "", errUnstorableSchedule
}

func policyFromColumn(c string) (schedule.MissPolicy, error) {
	for p, v := range policyColumns {
		if v == c {
			return p, nil
		}
	}
	return 0, errUnknownStoredValue
}

// weekdayBit is a weekday's bit in calendar_weekdays: Monday 1, Tuesday 2,
// ... Sunday 64.
func weekdayBit(w time.Weekday) int16 { return 1 << ((int(w) + 6) % 7) }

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
	case schedule.CalendarKind:
		c, err := calendarToColumns(s.Calendar)
		if err != nil {
			return scheduleColumns{}, err
		}
		return scheduleColumns{kind: kindCalendar, calendar: c, end: dateToPG(s.Calendar.End)}, nil
	}
	return scheduleColumns{}, errUnstorableSchedule
}

// calendarToColumns is a valid calendar rule's columns. The engine has
// checked the rule; what has no column is refused all the same.
func calendarToColumns(c schedule.Calendar) (calendarColumns, error) {
	pattern, ok := patternColumns[c.Pattern]
	if !ok || c.Every < 1 || c.Every > schedule.MaxEvery || c.From.IsZero() {
		return calendarColumns{}, errUnstorableSchedule
	}
	every := int32(c.Every) //nolint:gosec // G115: checked to be 1 to MaxEvery just above
	out := calendarColumns{pattern: &pattern, every: &every, from: dateToPG(c.From)}
	switch c.Pattern {
	case schedule.EveryInterval:
		unit, ok := unitColumns[c.Unit]
		if !ok {
			return calendarColumns{}, errUnstorableSchedule
		}
		out.unit = &unit
	case schedule.ChosenWeekdays:
		var set int16
		for _, w := range c.Weekdays {
			if _, ok := weekdayColumns[w]; !ok {
				return calendarColumns{}, errUnstorableSchedule
			}
			set |= weekdayBit(w)
		}
		if set == 0 {
			return calendarColumns{}, errUnstorableSchedule
		}
		out.weekdays = &set
	case schedule.DayOfMonth:
		if c.DayOfMonth < 1 || c.DayOfMonth > 31 {
			return calendarColumns{}, errUnstorableSchedule
		}
		day := int16(c.DayOfMonth) //nolint:gosec // G115: checked to be 1 to 31 just above
		out.dayOfMonth = &day
	case schedule.NthWeekday:
		if c.Weekday == nil || ((c.Ordinal < 1 || c.Ordinal > 4) && c.Ordinal != schedule.Last) {
			return calendarColumns{}, errUnstorableSchedule
		}
		weekday, ok := weekdayColumns[*c.Weekday]
		if !ok {
			return calendarColumns{}, errUnstorableSchedule
		}
		ordinal := int16(c.Ordinal) //nolint:gosec // G115: checked to be -1 or 1 to 4 just above
		out.ordinal, out.weekday = &ordinal, &weekday
	}
	return out, nil
}

// calendarFromColumns is the calendar rule of a task whose kind is calendar.
// Chosen weekdays come back Monday first, whatever order they were chosen
// in (the order is not part of the rule).
func calendarFromColumns(c calendarColumns, end pgtype.Date) (schedule.Schedule, error) {
	if c.pattern == nil || c.every == nil {
		return schedule.Schedule{}, errUnknownStoredValue
	}
	var pattern schedule.Pattern
	for p, v := range patternColumns {
		if v == *c.pattern {
			pattern = p
		}
	}
	from, err := dateFromPG(c.from)
	if err != nil {
		return schedule.Schedule{}, err
	}
	until, err := dateFromPG(end)
	if err != nil {
		return schedule.Schedule{}, err
	}
	out := schedule.Calendar{Pattern: pattern, Every: int(*c.every), From: from, End: until}
	switch pattern {
	case schedule.EveryInterval:
		if c.unit == nil {
			return schedule.Schedule{}, errUnknownStoredValue
		}
		for u, v := range unitColumns {
			if v == *c.unit {
				out.Unit = u
			}
		}
		if out.Unit == 0 {
			return schedule.Schedule{}, errUnknownStoredValue
		}
	case schedule.ChosenWeekdays:
		if c.weekdays == nil || *c.weekdays < 1 || *c.weekdays > 127 {
			return schedule.Schedule{}, errUnknownStoredValue
		}
		for _, w := range []time.Weekday{time.Monday, time.Tuesday, time.Wednesday, time.Thursday, time.Friday, time.Saturday, time.Sunday} {
			if *c.weekdays&weekdayBit(w) != 0 {
				out.Weekdays = append(out.Weekdays, w)
			}
		}
	case schedule.DayOfMonth:
		if c.dayOfMonth == nil {
			return schedule.Schedule{}, errUnknownStoredValue
		}
		out.DayOfMonth = int(*c.dayOfMonth)
	case schedule.NthWeekday:
		if c.ordinal == nil || c.weekday == nil {
			return schedule.Schedule{}, errUnknownStoredValue
		}
		out.Ordinal = int(*c.ordinal)
		found := false
		for w, v := range weekdayColumns {
			if v == *c.weekday {
				out.Weekday, found = &w, true
			}
		}
		if !found {
			return schedule.Schedule{}, errUnknownStoredValue
		}
	default:
		return schedule.Schedule{}, errUnknownStoredValue
	}
	return schedule.Schedule{Kind: schedule.CalendarKind, Calendar: out}, nil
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
	case kindCalendar:
		return calendarFromColumns(c.calendar, c.end)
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
		calendar: calendarColumns{
			pattern: row.CalendarPattern, every: row.CalendarEvery, unit: row.CalendarUnit, weekdays: row.CalendarWeekdays,
			dayOfMonth: row.CalendarDayOfMonth, ordinal: row.CalendarOrdinal, weekday: row.CalendarWeekday, from: row.CalendarFrom,
		},
	})
	if err != nil {
		return store.Task{}, err
	}
	policy, err := policyFromColumn(row.MissPolicy)
	if err != nil {
		return store.Task{}, err
	}
	at, err := timeOfDayFromPG(row.TimeOfDay)
	if err != nil {
		return store.Task{}, err
	}
	t := store.Task{
		ID: row.ID, Title: row.Title, Schedule: s, Policy: policy, TimeOfDay: at,
		AssigneeID: row.AssigneeID, Paused: row.PausedAt != nil, CreatedAt: row.CreatedAt, UpdatedAt: row.UpdatedAt,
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
		ID: row.ID, TaskID: row.TaskID, State: state,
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

// timeOfDayToPG is NULL for no time.
func timeOfDayToPG(t schedule.TimeOfDay) pgtype.Time {
	if t.IsZero() {
		return pgtype.Time{}
	}
	return pgtype.Time{Microseconds: (int64(t.Hour())*60 + int64(t.Minute())) * int64(time.Minute/time.Microsecond), Valid: true}
}

// timeOfDayFromPG is no time for NULL. A time with seconds, which the
// table's check refuses, is not one of ours.
func timeOfDayFromPG(t pgtype.Time) (schedule.TimeOfDay, error) {
	if !t.Valid {
		return schedule.TimeOfDay{}, nil
	}
	perMinute := int64(time.Minute / time.Microsecond)
	if t.Microseconds%perMinute != 0 {
		return schedule.TimeOfDay{}, errUnknownStoredValue
	}
	minutes := t.Microseconds / perMinute
	at, err := schedule.NewTimeOfDay(int(minutes/60), int(minutes%60))
	if err != nil {
		return schedule.TimeOfDay{}, errUnknownStoredValue
	}
	return at, nil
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
