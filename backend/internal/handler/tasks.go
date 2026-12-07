package handler

import (
	"context"
	"errors"
	"log/slog"
	"net/http"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Tasks is what the handler needs from the task service.
type Tasks interface {
	GetNow(ctx context.Context) (service.Now, error)
	Get(ctx context.Context, id uuid.UUID) (store.Task, error)
	Create(ctx context.Context, in service.TaskInput) (store.Task, error)
	Update(ctx context.Context, id uuid.UUID, in service.TaskInput) (store.Task, error)
	// Complete and Discard return the date of the next occurrence they set,
	// or the zero date when nothing follows.
	Complete(ctx context.Context, occurrenceID uuid.UUID) (schedule.Date, error)
	Discard(ctx context.Context, occurrenceID uuid.UUID) (schedule.Date, error)
	Undo(ctx context.Context, occurrenceID uuid.UUID) error
}

// WithTasks gives the handler the task service. It returns h.
func (h *Handler) WithTasks(tasks Tasks) *Handler {
	h.tasks = tasks
	return h
}

// Error codes of the task operations (see the contract). room_not_found,
// unavailable and invalid_schedule are shared with other operations.
const (
	codeInvalidTitle       = "invalid_title"
	codeInvalidNotes       = "invalid_notes"
	codeMemberNotFound     = "member_not_found"
	codeTooManyTasks       = "too_many_tasks"
	codeTaskNotFound       = "task_not_found"
	codeOccurrenceNotFound = "occurrence_not_found"
	codeOccurrenceNotOpen  = "occurrence_not_open"
	codeCannotUndo         = "cannot_undo"
)

func (h *Handler) GetNow(ctx context.Context, _ gen.GetNowRequestObject) (gen.GetNowResponseObject, error) {
	now, err := h.tasks.GetNow(ctx)
	if err != nil {
		return nil, err
	}
	return gen.GetNow200JSONResponse{
		Today:     dateToAPI(now.Today),
		DueToday:  nowEntriesToAPI(ctx, now.DueToday),
		StillOpen: nowEntriesToAPI(ctx, now.StillOpen),
		AnyTime:   nowEntriesToAPI(ctx, now.AnyTime),
	}, nil
}

func (h *Handler) GetTask(ctx context.Context, req gen.GetTaskRequestObject) (gen.GetTaskResponseObject, error) {
	task, err := h.tasks.Get(ctx, req.TaskId)
	switch {
	case err == nil:
		out, err := taskToAPI(task)
		if err != nil {
			return nil, err
		}
		return gen.GetTask200JSONResponse(out), nil
	case errors.Is(err, service.ErrTaskNotFound):
		return gen.GetTask404JSONResponse{TaskNotFoundJSONResponse: gen.TaskNotFoundJSONResponse(refuse(ctx, taskNotFound()))}, nil
	}
	return nil, err
}

func (h *Handler) CreateTask(ctx context.Context, req gen.CreateTaskRequestObject) (gen.CreateTaskResponseObject, error) {
	in, ok := taskInputFromAPI(req.Body)
	if !ok {
		return gen.CreateTask400JSONResponse(undecodableBody(ctx)), nil
	}
	task, err := h.tasks.Create(ctx, in)
	if err == nil {
		out, err := taskToAPI(task)
		if err != nil {
			return nil, err
		}
		return gen.CreateTask201JSONResponse(out), nil
	}
	var tooMany *service.TooManyError
	if r, ok := taskRefusal(err); ok {
		switch r.status {
		case http.StatusConflict:
			return gen.CreateTask409JSONResponse{TooManyTasksJSONResponse: gen.TooManyTasksJSONResponse(refuse(ctx, r))}, nil
		case http.StatusServiceUnavailable:
			return gen.CreateTask503JSONResponse{TasksBusyJSONResponse: gen.TasksBusyJSONResponse(refuse(ctx, r))}, nil
		}
		return gen.CreateTask422JSONResponse{InvalidTaskJSONResponse: gen.InvalidTaskJSONResponse(refuse(ctx, r))}, nil
	}
	var invalid *schedule.ValidationError
	switch {
	case errors.As(err, &invalid):
		return gen.CreateTask422JSONResponse{InvalidTaskJSONResponse: gen.InvalidTaskJSONResponse(invalidTaskSchedule(ctx, invalid))}, nil
	case errors.As(err, &tooMany):
		return gen.CreateTask429JSONResponse{TooManyRequestsJSONResponse: tooManyTaskWrites(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) UpdateTask(ctx context.Context, req gen.UpdateTaskRequestObject) (gen.UpdateTaskResponseObject, error) {
	in, ok := taskInputFromAPI(req.Body)
	if !ok {
		return gen.UpdateTask400JSONResponse(undecodableBody(ctx)), nil
	}
	task, err := h.tasks.Update(ctx, req.TaskId, in)
	if err == nil {
		out, err := taskToAPI(task)
		if err != nil {
			return nil, err
		}
		return gen.UpdateTask200JSONResponse(out), nil
	}
	var tooMany *service.TooManyError
	if r, ok := taskRefusal(err); ok {
		switch r.status {
		case http.StatusConflict:
			return gen.UpdateTask409JSONResponse{TooManyTasksJSONResponse: gen.TooManyTasksJSONResponse(refuse(ctx, r))}, nil
		case http.StatusServiceUnavailable:
			return gen.UpdateTask503JSONResponse{TasksBusyJSONResponse: gen.TasksBusyJSONResponse(refuse(ctx, r))}, nil
		}
		return gen.UpdateTask422JSONResponse{InvalidTaskJSONResponse: gen.InvalidTaskJSONResponse(refuse(ctx, r))}, nil
	}
	var invalid *schedule.ValidationError
	switch {
	case errors.Is(err, service.ErrTaskNotFound):
		return gen.UpdateTask404JSONResponse{TaskNotFoundJSONResponse: gen.TaskNotFoundJSONResponse(refuse(ctx, taskNotFound()))}, nil
	case errors.As(err, &invalid):
		return gen.UpdateTask422JSONResponse{InvalidTaskJSONResponse: gen.InvalidTaskJSONResponse(invalidTaskSchedule(ctx, invalid))}, nil
	case errors.As(err, &tooMany):
		return gen.UpdateTask429JSONResponse{TooManyRequestsJSONResponse: tooManyTaskWrites(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) CompleteOccurrence(ctx context.Context, req gen.CompleteOccurrenceRequestObject) (gen.CompleteOccurrenceResponseObject, error) {
	next, err := h.tasks.Complete(ctx, req.OccurrenceId)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.CompleteOccurrence200JSONResponse(occurrenceActed(next)), nil
	case errors.Is(err, service.ErrOccurrenceNotFound):
		return gen.CompleteOccurrence404JSONResponse{OccurrenceNotFoundJSONResponse: gen.OccurrenceNotFoundJSONResponse(refuse(ctx, occurrenceNotFound()))}, nil
	case errors.Is(err, service.ErrOccurrenceNotOpen):
		return gen.CompleteOccurrence409JSONResponse{OccurrenceNotOpenJSONResponse: gen.OccurrenceNotOpenJSONResponse(refuse(ctx, occurrenceNotOpen()))}, nil
	case errors.As(err, &tooMany):
		return gen.CompleteOccurrence429JSONResponse{TooManyRequestsJSONResponse: tooManyTaskWrites(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) DiscardOccurrence(ctx context.Context, req gen.DiscardOccurrenceRequestObject) (gen.DiscardOccurrenceResponseObject, error) {
	next, err := h.tasks.Discard(ctx, req.OccurrenceId)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.DiscardOccurrence200JSONResponse(occurrenceActed(next)), nil
	case errors.Is(err, service.ErrOccurrenceNotFound):
		return gen.DiscardOccurrence404JSONResponse{OccurrenceNotFoundJSONResponse: gen.OccurrenceNotFoundJSONResponse(refuse(ctx, occurrenceNotFound()))}, nil
	case errors.Is(err, service.ErrOccurrenceNotOpen):
		return gen.DiscardOccurrence409JSONResponse{OccurrenceNotOpenJSONResponse: gen.OccurrenceNotOpenJSONResponse(refuse(ctx, occurrenceNotOpen()))}, nil
	case errors.As(err, &tooMany):
		return gen.DiscardOccurrence429JSONResponse{TooManyRequestsJSONResponse: tooManyTaskWrites(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) UndoOccurrence(ctx context.Context, req gen.UndoOccurrenceRequestObject) (gen.UndoOccurrenceResponseObject, error) {
	err := h.tasks.Undo(ctx, req.OccurrenceId)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.UndoOccurrence204Response{}, nil
	case errors.Is(err, service.ErrOccurrenceNotFound):
		return gen.UndoOccurrence404JSONResponse{OccurrenceNotFoundJSONResponse: gen.OccurrenceNotFoundJSONResponse(refuse(ctx, occurrenceNotFound()))}, nil
	case errors.Is(err, service.ErrCannotUndo):
		return gen.UndoOccurrence409JSONResponse(refuse(ctx, refusal{status: http.StatusConflict, code: codeCannotUndo, id: i18n.ErrorCannotUndo})), nil
	case errors.As(err, &tooMany):
		return gen.UndoOccurrence429JSONResponse{TooManyRequestsJSONResponse: tooManyTaskWrites(ctx, tooMany)}, nil
	case errors.Is(err, service.ErrTasksBusy):
		r, _ := taskRefusal(err)
		return gen.UndoOccurrence503JSONResponse{TasksBusyJSONResponse: gen.TasksBusyJSONResponse(refuse(ctx, r))}, nil
	}
	return nil, err
}

// occurrenceActed is the answer to a completion or a discard: the date of
// the next occurrence it set, absent when nothing follows. Nothing about the
// occurrence that was closed.
func occurrenceActed(next schedule.Date) gen.OccurrenceActed {
	if next.IsZero() {
		return gen.OccurrenceActed{}
	}
	d := dateToAPI(next)
	return gen.OccurrenceActed{NextDate: &d}
}

// taskRefusal is the answer to a task refused by one of the task service's
// own rules (not the schedule engine's, not the rate limit).
func taskRefusal(err error) (refusal, bool) {
	unprocessable := func(code, field string, id i18n.MessageID) (refusal, bool) {
		return refusal{status: http.StatusUnprocessableEntity, code: code, field: field, id: id}, true
	}
	switch {
	case errors.Is(err, service.ErrTitleBlank):
		return unprocessable(codeInvalidTitle, "/title", i18n.ErrorInvalidTitleBlank)
	case errors.Is(err, service.ErrTitleTooLong):
		return unprocessable(codeInvalidTitle, "/title", i18n.ErrorInvalidTitleTooLong)
	case errors.Is(err, service.ErrTitleUnusable):
		return unprocessable(codeInvalidTitle, "/title", i18n.ErrorInvalidTitleCharacters)
	case errors.Is(err, service.ErrNotesTooLong):
		return unprocessable(codeInvalidNotes, "/notes", i18n.ErrorInvalidNotesTooLong)
	case errors.Is(err, service.ErrNotesUnusable):
		return unprocessable(codeInvalidNotes, "/notes", i18n.ErrorInvalidNotesCharacters)
	case errors.Is(err, service.ErrAssigneeNotFound):
		return unprocessable(codeMemberNotFound, "/assignee_id", i18n.ErrorTaskMemberNotFound)
	case errors.Is(err, service.ErrTaskRoomNotFound):
		return unprocessable(codeRoomNotFound, "/room_id", i18n.ErrorTaskRoomNotFound)
	case errors.Is(err, service.ErrTooManyTasks):
		return refusal{status: http.StatusConflict, code: codeTooManyTasks, id: i18n.ErrorTooManyTasks}, true
	case errors.Is(err, service.ErrTasksBusy):
		return refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorTasksBusy}, true
	}
	return refusal{}, false
}

// invalidTaskSchedule is the answer to a schedule the engine refuses: logged
// once, here, with the engine's field path and its stable reason, never the
// values the client sent.
func invalidTaskSchedule(ctx context.Context, invalid *schedule.ValidationError) gen.Error {
	observability.Refused(ctx, http.StatusUnprocessableEntity, codeInvalidSchedule, invalid.Field, string(invalid.Reason))
	return gen.Error{Code: codeInvalidSchedule, Message: invalid.Message(i18n.Language(ctx))}
}

// undecodableBody is the answer to a body the contract's validation let
// through but that does not map onto a task. The mapping error can quote the
// body: it is not logged.
func undecodableBody(ctx context.Context) gen.Error {
	observability.Refused(ctx, http.StatusBadRequest, "body_decode", "", i18n.Render(i18n.English, i18n.ErrorInvalidRequestBodyUndecodable, nil))
	return gen.Error{Code: codeInvalidRequest, Message: i18n.RenderContext(ctx, i18n.ErrorInvalidRequestBodyUndecodable, nil)}
}

// tooManyTaskWrites is the answer to a member who changes tasks faster than
// the limit allows.
func tooManyTaskWrites(ctx context.Context, e *service.TooManyError) gen.TooManyRequestsJSONResponse {
	return gen.TooManyRequestsJSONResponse{
		Body:    refuse(ctx, refusal{status: http.StatusTooManyRequests, code: codeTooManyRequests, id: i18n.ErrorTooManyRequests}),
		Headers: gen.TooManyRequestsResponseHeaders{RetryAfter: retryAfter(e.RetryAfter)},
	}
}

func taskNotFound() refusal {
	return refusal{status: http.StatusNotFound, code: codeTaskNotFound, id: i18n.ErrorTaskNotFound}
}

func occurrenceNotFound() refusal {
	return refusal{status: http.StatusNotFound, code: codeOccurrenceNotFound, id: i18n.ErrorOccurrenceNotFound}
}

func occurrenceNotOpen() refusal {
	return refusal{status: http.StatusConflict, code: codeOccurrenceNotOpen, id: i18n.ErrorOccurrenceNotOpen}
}

// taskInputFromAPI maps the contract's task onto the service's. A body that
// does not map (the contract's validation passed, so this is not expected)
// is false: a request that breaks the contract.
func taskInputFromAPI(body *gen.TaskInput) (service.TaskInput, bool) {
	if body == nil {
		return service.TaskInput{}, false
	}
	sch, err := taskScheduleFromAPI(body.Schedule)
	if err != nil {
		return service.TaskInput{}, false
	}
	in := service.TaskInput{
		Title:      body.Title,
		Schedule:   sch,
		AssigneeID: body.AssigneeId,
		RoomID:     body.RoomId,
	}
	if body.Notes != nil {
		in.Notes = *body.Notes
	}
	return in, true
}

// taskScheduleFromAPI maps a task's schedule onto the engine's, with the
// same reading as the schedule preview's (scheduleFromAPI). Only the kinds a
// task can have in this version map; the contract refuses the others first.
func taskScheduleFromAPI(in gen.TaskSchedule) (schedule.Schedule, error) {
	raw, err := in.MarshalJSON()
	if err != nil {
		return schedule.Schedule{}, err
	}
	var full gen.Schedule
	if err := full.UnmarshalJSON(raw); err != nil {
		return schedule.Schedule{}, err
	}
	out, err := scheduleFromAPI(full)
	if err != nil {
		return schedule.Schedule{}, err
	}
	if out.Kind != schedule.OneOffKind && out.Kind != schedule.AfterCompletionKind {
		return schedule.Schedule{}, errTaskKind
	}
	return out, nil
}

// errTaskKind is a schedule kind a task cannot have in this version (a
// calendar one, which the contract refuses before this).
var errTaskKind = errors.New("a task cannot have this kind of schedule yet")

// taskScheduleToAPI is the contract's form of a task's schedule.
func taskScheduleToAPI(s schedule.Schedule) (gen.TaskSchedule, error) {
	var out gen.TaskSchedule
	switch s.Kind {
	case schedule.OneOffKind:
		o, err := oneOffToAPI(s)
		if err != nil {
			return out, err
		}
		err = out.FromOneOffSchedule(o)
		return out, err
	case schedule.AfterCompletionKind:
		a := s.AfterCompletion
		v := gen.AfterCompletionSchedule{
			Kind: gen.AfterCompletion, Every: a.Interval.Every, Unit: unitToAPI(a.Interval.Unit), FirstDue: dateToAPI(a.FirstDue),
		}
		if !a.End.IsZero() {
			end := dateToAPI(a.End)
			v.End = &end
		}
		err := out.FromAfterCompletionSchedule(v)
		return out, err
	}
	return out, errTaskKind
}

// unitToAPI is the contract's name of an interval unit.
func unitToAPI(u schedule.Unit) gen.IntervalUnit {
	switch u {
	case schedule.Days:
		return gen.Days
	case schedule.Weeks:
		return gen.Weeks
	case schedule.Months:
		return gen.Months
	}
	return gen.Years
}

// oneOffToAPI is the contract's form of a one-off schedule.
func oneOffToAPI(s schedule.Schedule) (gen.OneOffSchedule, error) {
	out := gen.OneOffSchedule{Kind: gen.OneOff}
	if s.Kind != schedule.OneOffKind {
		return out, errNotOneOff
	}
	var err error
	switch s.OneOff.Mode {
	case schedule.ScheduledDay:
		err = out.When.FromOneOffOnDay(gen.OneOffOnDay{Mode: gen.ScheduledDay, Date: dateToAPI(s.OneOff.Date)})
	case schedule.Deadline:
		err = out.When.FromOneOffByDeadline(gen.OneOffByDeadline{Mode: gen.Deadline, Date: dateToAPI(s.OneOff.Date)})
	case schedule.NoDate:
		err = out.When.FromOneOffNoDate(gen.OneOffNoDate{Mode: gen.NoDate})
	default:
		err = errNotOneOff
	}
	return out, err
}

// errNotOneOff is a schedule that is not one-off, given as one.
var errNotOneOff = errors.New("the task's schedule is not one-off")

func taskToAPI(t store.Task) (gen.Task, error) {
	sch, err := taskScheduleToAPI(t.Schedule)
	if err != nil {
		return gen.Task{}, err
	}
	out := gen.Task{Id: t.ID, Title: t.Title, Schedule: sch, AssigneeId: t.AssigneeID, RoomId: t.RoomID}
	if t.Notes != "" {
		notes := t.Notes
		out.Notes = &notes
	}
	return out, nil
}

// nowEntriesToAPI is the section in its order; never nil, so that an empty
// section is [] and not null. An entry whose schedule the contract cannot
// carry is left out, and logged as an error with its ids: none exists yet,
// since only one-off and repeats-after-completion tasks are stored, so one
// is a bug.
func nowEntriesToAPI(ctx context.Context, list []store.NowOccurrence) []gen.NowEntry {
	out := make([]gen.NowEntry, 0, len(list))
	for _, o := range list {
		sch, err := taskScheduleToAPI(o.Task.Schedule)
		if err != nil {
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "entry left out of Now: its schedule cannot be sent",
				slog.String(observability.KeyTaskID, o.Task.ID.String()), slog.String(observability.KeyOccurrenceID, o.ID.String()),
				observability.Err(err))
			continue
		}
		e := gen.NowEntry{OccurrenceId: o.ID, TaskId: o.Task.ID, Title: o.Task.Title, Schedule: sch}
		if !o.Due.IsZero() {
			d := dateToAPI(o.Due)
			e.Date = &d
		}
		if o.Assignee != nil {
			m := memberToAPI(*o.Assignee)
			e.Assignee = &m
		}
		if o.Room != nil {
			r := roomToAPI(*o.Room)
			e.Room = &r
		}
		out = append(out, e)
	}
	return out
}
