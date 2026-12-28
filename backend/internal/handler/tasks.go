package handler

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"time"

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
	GetUpcoming(ctx context.Context) (service.Upcoming, error)
	Get(ctx context.Context, id uuid.UUID) (service.TaskDetail, error)
	Create(ctx context.Context, in service.TaskInput) (service.SavedTask, error)
	Update(ctx context.Context, id uuid.UUID, in service.TaskInput) (service.SavedTask, error)
	// Complete and Discard return the date of the next occurrence they set,
	// or the zero date when nothing follows.
	Complete(ctx context.Context, occurrenceID uuid.UUID) (service.Following, error)
	Discard(ctx context.Context, occurrenceID uuid.UUID) (service.Following, error)
	Undo(ctx context.Context, occurrenceID uuid.UUID) error
	SetStepTicked(ctx context.Context, occurrenceID, stepID uuid.UUID, ticked bool) error
	ListTasks(ctx context.Context) (service.TaskList, error)
	Pause(ctx context.Context, id uuid.UUID) (service.SavedTask, error)
	Resume(ctx context.Context, id uuid.UUID) (service.SavedTask, error)
	Delete(ctx context.Context, id uuid.UUID) error
}

// WithTasks gives the handler the task service. It returns h.
func (h *Handler) WithTasks(tasks Tasks) *Handler {
	h.tasks = tasks
	return h
}

// Error codes of the task operations (see the contract).
// unavailable and invalid_schedule are shared with other operations.
const (
	codeInvalidTitle       = "invalid_title"
	codeInvalidNotes       = "invalid_notes"
	codeMemberNotFound     = "member_not_found"
	codeTooManyTaskPlaces  = "too_many_task_places"
	codeInvalidTaskStep    = "invalid_task_step"
	codeTooManyTaskSteps   = "too_many_task_steps"
	codeTooManyTaskItems   = "too_many_task_items"
	codeTooManyTasks       = "too_many_tasks"
	codeTaskNotFound       = "task_not_found"
	codeOccurrenceNotFound = "occurrence_not_found"
	codeOccurrenceNotOpen  = "occurrence_not_open"
	codeCannotUndo         = "cannot_undo"
	codeInvalidTimeOfDay   = "invalid_time_of_day"
	codeTaskNotRepeating   = "task_not_repeating"
	codeTaskEnded          = "task_ended"
	codeTooManyPaused      = "too_many_paused_tasks"
)

func (h *Handler) GetNow(ctx context.Context, _ gen.GetNowRequestObject) (gen.GetNowResponseObject, error) {
	now, err := h.tasks.GetNow(ctx)
	if errors.Is(err, service.ErrTasksBusy) {
		r := refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorNowBusy}
		return gen.GetNow503JSONResponse{NowBusyJSONResponse: gen.NowBusyJSONResponse(refuse(ctx, r))}, nil
	}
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

func (h *Handler) GetUpcoming(ctx context.Context, _ gen.GetUpcomingRequestObject) (gen.GetUpcomingResponseObject, error) {
	up, err := h.tasks.GetUpcoming(ctx)
	if errors.Is(err, service.ErrTasksBusy) {
		r := refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorNowBusy}
		return gen.GetUpcoming503JSONResponse{NowBusyJSONResponse: gen.NowBusyJSONResponse(refuse(ctx, r))}, nil
	}
	if err != nil {
		return nil, err
	}
	tasks, sent := upcomingTasksToAPI(ctx, up.Tasks)
	days := make([]gen.UpcomingDay, 0, len(up.Days))
	for _, d := range up.Days {
		entries := upcomingEntriesToAPI(d.Entries, sent)
		if len(entries) == 0 {
			continue // every task of the day was left out
		}
		days = append(days, gen.UpcomingDay{Date: dateToAPI(d.Date), Entries: entries})
	}
	return gen.GetUpcoming200JSONResponse{Today: dateToAPI(up.Today), From: dateToAPI(up.From), To: dateToAPI(up.To), Tasks: tasks, Days: days}, nil
}

func (h *Handler) GetTask(ctx context.Context, req gen.GetTaskRequestObject) (gen.GetTaskResponseObject, error) {
	task, err := h.tasks.Get(ctx, req.TaskId)
	switch {
	case err == nil:
		out, err := taskToAPI(task.Task, task.Items, task.Open)
		if err != nil {
			return nil, err
		}
		done := make([]gen.TaskCompletion, 0, len(task.DoneBefore))
		for _, completion := range task.DoneBefore {
			done = append(done, gen.TaskCompletion{Date: dateToAPI(completion.Date), MemberId: completion.MemberID})
		}
		return gen.GetTask200JSONResponse{
			Id: out.Id, Title: out.Title, Notes: out.Notes, Schedule: out.Schedule,
			TimeOfDay: out.TimeOfDay, MissPolicy: out.MissPolicy, Paused: out.Paused,
			AssigneeId: out.AssigneeId, Places: out.Places, OpenOccurrenceId: out.OpenOccurrenceId, Steps: out.Steps, Items: out.Items, DoneBefore: done,
		}, nil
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
		out, err := taskToAPI(task.Task, task.Items, task.Open)
		if err != nil {
			return nil, err
		}
		return gen.CreateTask201JSONResponse(savedTaskToAPI(out, task.ShowsOnNowFrom)), nil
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
		out, err := taskToAPI(task.Task, task.Items, task.Open)
		if err != nil {
			return nil, err
		}
		return gen.UpdateTask200JSONResponse(savedTaskToAPI(out, task.ShowsOnNowFrom)), nil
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

func (h *Handler) SetStepTicked(ctx context.Context, req gen.SetStepTickedRequestObject) (gen.SetStepTickedResponseObject, error) {
	if req.Body == nil {
		return gen.SetStepTicked400JSONResponse(undecodableBody(ctx)), nil
	}
	err := h.tasks.SetStepTicked(ctx, req.OccurrenceId, req.StepId, req.Body.Ticked)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.SetStepTicked204Response{}, nil
	case errors.Is(err, service.ErrOccurrenceNotFound):
		return gen.SetStepTicked404JSONResponse{OccurrenceNotFoundJSONResponse: gen.OccurrenceNotFoundJSONResponse(refuse(ctx, occurrenceNotFound()))}, nil
	case errors.Is(err, service.ErrOccurrenceNotOpen):
		return gen.SetStepTicked409JSONResponse{OccurrenceNotOpenJSONResponse: gen.OccurrenceNotOpenJSONResponse(refuse(ctx, occurrenceNotOpen()))}, nil
	case errors.As(err, &tooMany):
		return gen.SetStepTicked429JSONResponse{TooManyRequestsJSONResponse: tooManyTaskWrites(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) ListTasks(ctx context.Context, _ gen.ListTasksRequestObject) (gen.ListTasksResponseObject, error) {
	list, err := h.tasks.ListTasks(ctx)
	if errors.Is(err, service.ErrTasksBusy) {
		r := refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorNowBusy}
		return gen.ListTasks503JSONResponse{NowBusyJSONResponse: gen.NowBusyJSONResponse(refuse(ctx, r))}, nil
	}
	if err != nil {
		return nil, err
	}
	return gen.ListTasks200JSONResponse{
		Today: dateToAPI(list.Today), Running: runningTasksToAPI(ctx, list.Running), Paused: pausedTasksToAPI(ctx, list.Paused),
	}, nil
}

func (h *Handler) PauseTask(ctx context.Context, req gen.PauseTaskRequestObject) (gen.PauseTaskResponseObject, error) {
	task, err := h.tasks.Pause(ctx, req.TaskId)
	if err == nil {
		out, err := taskToAPI(task.Task, task.Items, task.Open)
		if err != nil {
			return nil, err
		}
		return gen.PauseTask200JSONResponse(savedTaskToAPI(out, task.ShowsOnNowFrom)), nil
	}
	var tooMany *service.TooManyError
	switch {
	case errors.Is(err, service.ErrTaskNotFound):
		return gen.PauseTask404JSONResponse{TaskNotFoundJSONResponse: gen.TaskNotFoundJSONResponse(refuse(ctx, taskNotFound()))}, nil
	case errors.Is(err, service.ErrTaskNotRepeating):
		return gen.PauseTask422JSONResponse{TaskNotRepeatingJSONResponse: gen.TaskNotRepeatingJSONResponse(refuse(ctx, taskNotRepeating()))}, nil
	case errors.Is(err, service.ErrTaskEnded):
		return gen.PauseTask409JSONResponse(refuse(ctx, refusal{status: http.StatusConflict, code: codeTaskEnded, id: i18n.ErrorTaskEnded})), nil
	case errors.Is(err, service.ErrTooManyPaused):
		return gen.PauseTask409JSONResponse(refuse(ctx, refusal{status: http.StatusConflict, code: codeTooManyPaused, id: i18n.ErrorTooManyPausedTasks})), nil
	case errors.Is(err, service.ErrTasksBusy):
		r, _ := taskRefusal(err)
		return gen.PauseTask503JSONResponse{TasksBusyJSONResponse: gen.TasksBusyJSONResponse(refuse(ctx, r))}, nil
	case errors.As(err, &tooMany):
		return gen.PauseTask429JSONResponse{TooManyRequestsJSONResponse: tooManyTaskWrites(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) ResumeTask(ctx context.Context, req gen.ResumeTaskRequestObject) (gen.ResumeTaskResponseObject, error) {
	task, err := h.tasks.Resume(ctx, req.TaskId)
	if err == nil {
		out, err := taskToAPI(task.Task, task.Items, task.Open)
		if err != nil {
			return nil, err
		}
		return gen.ResumeTask200JSONResponse(savedTaskToAPI(out, task.ShowsOnNowFrom)), nil
	}
	var tooMany *service.TooManyError
	switch {
	case errors.Is(err, service.ErrTaskNotFound):
		return gen.ResumeTask404JSONResponse{TaskNotFoundJSONResponse: gen.TaskNotFoundJSONResponse(refuse(ctx, taskNotFound()))}, nil
	case errors.Is(err, service.ErrTaskNotRepeating):
		return gen.ResumeTask422JSONResponse{TaskNotRepeatingJSONResponse: gen.TaskNotRepeatingJSONResponse(refuse(ctx, taskNotRepeating()))}, nil
	case errors.Is(err, service.ErrTaskEnded):
		return gen.ResumeTask409JSONResponse(refuse(ctx, refusal{status: http.StatusConflict, code: codeTaskEnded, id: i18n.ErrorTaskEnded})), nil
	case errors.Is(err, service.ErrTooManyTasks):
		r, _ := taskRefusal(err)
		return gen.ResumeTask409JSONResponse(refuse(ctx, r)), nil
	case errors.Is(err, service.ErrTasksBusy):
		r, _ := taskRefusal(err)
		return gen.ResumeTask503JSONResponse{TasksBusyJSONResponse: gen.TasksBusyJSONResponse(refuse(ctx, r))}, nil
	case errors.As(err, &tooMany):
		return gen.ResumeTask429JSONResponse{TooManyRequestsJSONResponse: tooManyTaskWrites(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) DeleteTask(ctx context.Context, req gen.DeleteTaskRequestObject) (gen.DeleteTaskResponseObject, error) {
	err := h.tasks.Delete(ctx, req.TaskId)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.DeleteTask204Response{}, nil
	case errors.Is(err, service.ErrTaskNotFound):
		return gen.DeleteTask404JSONResponse{TaskNotFoundJSONResponse: gen.TaskNotFoundJSONResponse(refuse(ctx, taskNotFound()))}, nil
	case errors.Is(err, service.ErrTasksBusy):
		r, _ := taskRefusal(err)
		return gen.DeleteTask503JSONResponse{TasksBusyJSONResponse: gen.TasksBusyJSONResponse(refuse(ctx, r))}, nil
	case errors.As(err, &tooMany):
		return gen.DeleteTask429JSONResponse{TooManyRequestsJSONResponse: tooManyTaskWrites(ctx, tooMany)}, nil
	}
	return nil, err
}

// occurrenceActed is the answer to a completion or a discard: the id and date
// of the next occurrence it set, both absent when nothing follows. Nothing
// about the occurrence that was closed.
func occurrenceActed(next service.Following) gen.OccurrenceActed {
	if next == (service.Following{}) {
		return gen.OccurrenceActed{}
	}
	d := dateToAPI(next.Date)
	return gen.OccurrenceActed{NextDate: &d, NextOccurrenceId: &next.ID}
}

// taskRefusal is the answer to a task refused by one of the task service's
// own rules (not the schedule engine's, not the rate limit).
func taskRefusal(err error) (refusal, bool) {
	unprocessable := func(code, field string, id i18n.MessageID) (refusal, bool) {
		return refusal{status: http.StatusUnprocessableEntity, code: code, field: field, id: id}, true
	}
	if r, ok := timeOfDayRefusal(err, "/time_of_day"); ok {
		return r, true
	}
	var step *service.StepTextError
	if errors.As(err, &step) {
		id := i18n.ErrorInvalidTaskStepCharacters
		switch {
		case errors.Is(step.Reason, service.ErrStepBlank):
			id = i18n.ErrorInvalidTaskStepBlank
		case errors.Is(step.Reason, service.ErrStepTooLong):
			id = i18n.ErrorInvalidTaskStepTooLong
		}
		return unprocessable(codeInvalidTaskStep, fmt.Sprintf("/steps/%d/text", step.Index), id)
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
	case errors.Is(err, service.ErrTaskPlaceNotFound):
		return unprocessable(codePlaceNotFound, "/place_ids", i18n.ErrorTaskPlaceNotFound)
	case errors.Is(err, service.ErrTooManyTaskPlaces):
		return unprocessable(codeTooManyTaskPlaces, "/place_ids", i18n.ErrorTooManyTaskPlaces)
	case errors.Is(err, service.ErrTooManyTaskSteps):
		return unprocessable(codeTooManyTaskSteps, "/steps", i18n.ErrorTooManyTaskSteps)
	case errors.Is(err, service.ErrTooManyTaskItems):
		return unprocessable(codeTooManyTaskItems, "/item_ids", i18n.ErrorTooManyTaskItems)
	case errors.Is(err, service.ErrTaskItemNotFound):
		return unprocessable(codeItemNotFound, "/item_ids", i18n.ErrorTaskItemNotFound)
	case errors.Is(err, service.ErrTooManyTasks):
		return refusal{status: http.StatusConflict, code: codeTooManyTasks, id: i18n.ErrorTooManyTasks}, true
	case errors.Is(err, service.ErrTasksBusy):
		return refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorTasksBusy}, true
	}
	return refusal{}, false
}

// timeOfDayRefusal is the answer to a time of day the task service refuses,
// sent as field (the body's time_of_day, or the preview's timeOfDay).
func timeOfDayRefusal(err error, field string) (refusal, bool) {
	switch {
	case errors.Is(err, service.ErrInvalidTimeOfDay):
		return refusal{status: http.StatusUnprocessableEntity, code: codeInvalidTimeOfDay, field: field, id: i18n.ErrorInvalidTimeOfDay}, true
	case errors.Is(err, service.ErrTimeOfDayUndated):
		return refusal{status: http.StatusUnprocessableEntity, code: codeInvalidTimeOfDay, field: field, id: i18n.ErrorTimeOfDayUndated}, true
	}
	return refusal{}, false
}

// invalidTaskSchedule is the answer to a schedule the engine refuses: logged
// once, here, with the engine's field path and its stable reason, never the
// values the client sent.
func invalidTaskSchedule(ctx context.Context, invalid *schedule.ValidationError) gen.Error {
	observability.Refused(ctx, http.StatusUnprocessableEntity, codeInvalidSchedule, invalid.Field, string(invalid.Reason))
	return gen.Error{Code: codeInvalidSchedule, Message: invalid.Message(i18n.Language(ctx)), Field: &invalid.Field}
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

func taskNotRepeating() refusal {
	return refusal{status: http.StatusUnprocessableEntity, code: codeTaskNotRepeating, id: i18n.ErrorTaskNotRepeating}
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
	sch, err := scheduleFromAPI(body.Schedule)
	if err != nil {
		return service.TaskInput{}, false
	}
	in := service.TaskInput{
		Title:      body.Title,
		Schedule:   sch,
		TimeOfDay:  body.TimeOfDay,
		AssigneeID: body.AssigneeId,
		PlaceIDs:   body.PlaceIds,
		ItemIDs:    body.ItemIds,
	}
	if body.Steps != nil {
		steps := make([]service.StepInput, len(*body.Steps))
		for i, step := range *body.Steps {
			steps[i] = service.StepInput{ID: step.Id, Text: step.Text}
		}
		in.Steps = &steps
	}
	if body.MissPolicy != nil {
		in.Policy = missPolicyFromAPI(*body.MissPolicy)
	}
	if body.Notes != nil {
		in.Notes = *body.Notes
	}
	return in, true
}

// errTaskKind is a stored schedule whose kind the contract has no form for.
var errTaskKind = errors.New("the task's schedule has no form in the contract")

// noPolicy is outside the engine's miss policies, so a value the contract
// allows but the engine does not know is refused, never taken as the
// default.
const noPolicy = schedule.MissPolicy(-1)

func missPolicyFromAPI(p gen.MissPolicy) schedule.MissPolicy {
	switch p {
	case gen.AutoDiscard:
		return schedule.AutoDiscard
	case gen.StaysUntilHandled:
		return schedule.StaysUntilHandled
	}
	return noPolicy
}

// missPolicyToAPI is the contract's name of a miss policy.
func missPolicyToAPI(p schedule.MissPolicy) gen.MissPolicy {
	if p == schedule.AutoDiscard {
		return gen.AutoDiscard
	}
	return gen.StaysUntilHandled
}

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
			Kind: gen.AfterCompletionScheduleKindAfterCompletion, Every: a.Interval.Every, Unit: unitToAPI(a.Interval.Unit), FirstDue: dateToAPI(a.FirstDue),
		}
		if !a.End.IsZero() {
			end := dateToAPI(a.End)
			v.End = &end
		}
		err := out.FromAfterCompletionSchedule(v)
		return out, err
	case schedule.CalendarKind:
		v, err := calendarToAPI(s.Calendar)
		if err != nil {
			return out, err
		}
		err = out.FromCalendarSchedule(v)
		return out, err
	}
	return out, errTaskKind
}

// calendarToAPI is the contract's form of a calendar schedule.
func calendarToAPI(c schedule.Calendar) (gen.CalendarSchedule, error) {
	out := gen.CalendarSchedule{Kind: gen.Calendar, From: dateToAPI(c.From)}
	if !c.End.IsZero() {
		end := dateToAPI(c.End)
		out.End = &end
	}
	var err error
	switch c.Pattern {
	case schedule.EveryInterval:
		err = out.Rule.FromIntervalRule(gen.IntervalRule{Pattern: gen.Interval, Every: c.Every, Unit: unitToAPI(c.Unit)})
	case schedule.ChosenWeekdays:
		ws := make([]gen.Weekday, len(c.Weekdays))
		for i, w := range c.Weekdays {
			ws[i] = weekdayToAPI(w)
		}
		err = out.Rule.FromWeekdaysRule(gen.WeekdaysRule{Pattern: gen.Weekdays, Every: c.Every, Weekdays: ws})
	case schedule.DayOfMonth:
		err = out.Rule.FromDayOfMonthRule(gen.DayOfMonthRule{Pattern: gen.DayOfMonth, Every: c.Every, Day: c.DayOfMonth})
	case schedule.NthWeekday:
		if c.Weekday == nil {
			return out, errTaskKind
		}
		err = out.Rule.FromNthWeekdayRule(gen.NthWeekdayRule{
			Pattern: gen.NthWeekday, Every: c.Every, Ordinal: ordinalToAPI(c.Ordinal), Weekday: weekdayToAPI(*c.Weekday),
		})
	default:
		err = errTaskKind
	}
	return out, err
}

// weekdayToAPI is the contract's name of a weekday.
func weekdayToAPI(w time.Weekday) gen.Weekday {
	switch w {
	case time.Monday:
		return gen.Monday
	case time.Tuesday:
		return gen.Tuesday
	case time.Wednesday:
		return gen.Wednesday
	case time.Thursday:
		return gen.Thursday
	case time.Friday:
		return gen.Friday
	case time.Saturday:
		return gen.Saturday
	}
	return gen.Sunday
}

// ordinalToAPI is the contract's name of an Nth weekday's ordinal.
func ordinalToAPI(o int) gen.NthWeekdayRuleOrdinal {
	switch o {
	case 1:
		return gen.First
	case 2:
		return gen.Second
	case 3:
		return gen.Third
	case 4:
		return gen.Fourth
	}
	return gen.Last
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

// savedTaskToAPI is a task just saved, and the first day it will be on Now
// when that is later than today (left out when zero).
func savedTaskToAPI(t gen.Task, showsOnNowFrom schedule.Date) gen.SavedTask {
	out := gen.SavedTask{
		Id: t.Id, Title: t.Title, Notes: t.Notes, Schedule: t.Schedule, TimeOfDay: t.TimeOfDay, MissPolicy: t.MissPolicy,
		Paused: t.Paused, AssigneeId: t.AssigneeId, Places: t.Places, OpenOccurrenceId: t.OpenOccurrenceId, Steps: t.Steps, Items: t.Items,
	}
	if !showsOnNowFrom.IsZero() {
		d := dateToAPI(showsOnNowFrom)
		out.ShowsOnNowFrom = &d
	}
	return out
}

// taskToAPI is a task, with the items it names and its open occurrence (the
// nil id when it has none).
func taskToAPI(t store.Task, items []service.LocatedItem, open uuid.UUID) (gen.Task, error) {
	sch, err := taskScheduleToAPI(t.Schedule)
	if err != nil {
		return gen.Task{}, err
	}
	out := gen.Task{
		Id: t.ID, Title: t.Title, Schedule: sch, TimeOfDay: timeOfDayToAPI(t.TimeOfDay),
		MissPolicy: missPolicyToAPI(t.Policy), Paused: t.Paused, AssigneeId: t.AssigneeID, Places: taskPlacesToAPI(t.Places),
		Steps: taskStepsToAPI(t.Steps), Items: locatedItemsToAPI(items),
	}
	if open != uuid.Nil {
		out.OpenOccurrenceId = &open
	}
	if t.Notes != "" {
		notes := t.Notes
		out.Notes = &notes
	}
	return out, nil
}

// nowEntriesToAPI is the section in its order; never nil, so that an empty
// section is [] and not null. An entry whose schedule the contract cannot
// carry is left out, and logged as an error with its ids: every kind the
// engine has a form in the contract, so one is a bug.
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
		e := gen.NowEntry{
			OccurrenceId: o.ID, TaskId: o.Task.ID, Title: o.Task.Title, Schedule: sch,
			TimeOfDay: timeOfDayToAPI(o.Task.TimeOfDay), Places: taskPlacesToAPI(o.Task.Places), Steps: taskStepsToAPI(o.Task.Steps),
		}
		if !o.Due.IsZero() {
			d := dateToAPI(o.Due)
			e.Date = &d
		}
		if o.Assignee != nil {
			m := memberToAPI(*o.Assignee)
			e.Assignee = &m
		}
		out = append(out, e)
	}
	return out
}

// timeOfDayToAPI is the contract's form of a task's time of day, HH:MM; nil
// for none.
func timeOfDayToAPI(t schedule.TimeOfDay) *gen.TimeOfDay {
	if t.IsZero() {
		return nil
	}
	v := t.String()
	return &v
}

// upcomingTasksToAPI is the tasks of Upcoming, each converted once; never
// nil. A task whose schedule the contract cannot carry is left out, with all
// its entries, and logged once as an error with its id, as for Now. The set
// holds the ids of the tasks that are in the answer.
func upcomingTasksToAPI(ctx context.Context, list []store.NowOccurrence) ([]gen.UpcomingTask, map[uuid.UUID]struct{}) {
	out := make([]gen.UpcomingTask, 0, len(list))
	sent := make(map[uuid.UUID]struct{}, len(list))
	for _, o := range list {
		sch, err := taskScheduleToAPI(o.Task.Schedule)
		if err != nil {
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "task left out of Upcoming: its schedule cannot be sent",
				slog.String(observability.KeyTaskID, o.Task.ID.String()), observability.Err(err))
			continue
		}
		t := gen.UpcomingTask{
			Id: o.Task.ID, Title: o.Task.Title, Schedule: sch,
			TimeOfDay: timeOfDayToAPI(o.Task.TimeOfDay), Places: taskPlacesToAPI(o.Task.Places), Steps: taskStepsToAPI(o.Task.Steps),
		}
		if o.Assignee != nil {
			m := memberToAPI(*o.Assignee)
			t.Assignee = &m
		}
		out = append(out, t)
		sent[o.Task.ID] = struct{}{}
	}
	return out, sent
}

// upcomingEntriesToAPI is a day's entries in their order, without those of a
// task that is not in sent; never nil.
func upcomingEntriesToAPI(list []service.UpcomingEntry, sent map[uuid.UUID]struct{}) []gen.UpcomingEntry {
	out := make([]gen.UpcomingEntry, 0, len(list))
	for _, u := range list {
		o := u.Occurrence
		if _, ok := sent[o.Task.ID]; !ok {
			continue
		}
		e := gen.UpcomingEntry{TaskId: o.Task.ID, Actionable: u.Actionable, Deadline: u.Deadline}
		if u.Actionable {
			id := o.ID
			e.OccurrenceId = &id
		}
		out = append(out, e)
	}
	return out
}

// nextToAPI is the contract's name of when a running task is next.
func nextToAPI(n service.Next) gen.TaskNext {
	switch n {
	case service.NextToday:
		return gen.NextToday
	case service.NextOnListNow:
		return gen.NextOnListNow
	case service.NextDeadline:
		return gen.NextDeadline
	case service.NextAnyTime:
		return gen.NextAnyTime
	}
	return gen.NextDate
}

// runningTasksToAPI is the running tasks in their order; never nil. A task
// whose schedule the contract cannot carry is left out and logged as an
// error with its id, as for Now. The date goes with next only where next
// has one: never for on_list_now.
func runningTasksToAPI(ctx context.Context, list []service.RunningTask) []gen.RunningTask {
	out := make([]gen.RunningTask, 0, len(list))
	for _, r := range list {
		sch, err := taskScheduleToAPI(r.Task.Schedule)
		if err != nil {
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "task left out of the list: its schedule cannot be sent",
				slog.String(observability.KeyTaskID, r.Task.ID.String()), observability.Err(err))
			continue
		}
		t := gen.RunningTask{
			Id: r.Task.ID, Title: r.Task.Title, Schedule: sch, TimeOfDay: timeOfDayToAPI(r.Task.TimeOfDay), Next: nextToAPI(r.Next),
			Assignee: listedAssignee(r.ListedTask), Places: taskPlacesToAPI(r.Task.Places), Steps: taskStepsToAPI(r.Task.Steps),
		}
		if (r.Next == service.NextDate || r.Next == service.NextDeadline) && !r.Date.IsZero() {
			d := dateToAPI(r.Date)
			t.NextDate = &d
		}
		out = append(out, t)
	}
	return out
}

// pausedTasksToAPI is the paused tasks in their order; never nil. Nothing
// about when or by whom a task was paused, and no time of day: a paused row
// shows none.
func pausedTasksToAPI(ctx context.Context, list []store.ListedTask) []gen.PausedTask {
	out := make([]gen.PausedTask, 0, len(list))
	for _, l := range list {
		sch, err := taskScheduleToAPI(l.Task.Schedule)
		if err != nil {
			observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "task left out of the list: its schedule cannot be sent",
				slog.String(observability.KeyTaskID, l.Task.ID.String()), observability.Err(err))
			continue
		}
		out = append(out, gen.PausedTask{
			Id: l.Task.ID, Title: l.Task.Title, Schedule: sch, Assignee: listedAssignee(l),
			Places: taskPlacesToAPI(l.Task.Places), Steps: taskStepsToAPI(l.Task.Steps),
		})
	}
	return out
}

func listedAssignee(l store.ListedTask) *gen.HouseholdMember {
	if l.Assignee == nil {
		return nil
	}
	m := memberToAPI(*l.Assignee)
	return &m
}

// taskPlacesToAPI is the places a task is at, in their order; never nil.
func taskPlacesToAPI(places []store.TaskPlace) []gen.TaskPlace {
	out := make([]gen.TaskPlace, len(places))
	for i, p := range places {
		out[i] = gen.TaskPlace{Id: p.ID, Name: p.Name, RoomId: p.RoomID}
	}
	return out
}

// taskStepsToAPI is the steps of a task, in their order; never nil.
func taskStepsToAPI(steps []store.TaskStep) []gen.TaskStep {
	out := make([]gen.TaskStep, len(steps))
	for i, s := range steps {
		out[i] = gen.TaskStep{Id: s.ID, Text: s.Text, Ticked: s.Ticked}
	}
	return out
}
