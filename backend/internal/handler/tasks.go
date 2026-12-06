package handler

import (
	"context"
	"errors"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
)

// errTasksNotBuilt is what every operation on tasks, occurrences and Now
// answers until they are served from the backend.
var errTasksNotBuilt = errors.New("tasks: not built yet")

func (h *Handler) GetNow(context.Context, gen.GetNowRequestObject) (gen.GetNowResponseObject, error) {
	return nil, errTasksNotBuilt
}

func (h *Handler) CreateTask(context.Context, gen.CreateTaskRequestObject) (gen.CreateTaskResponseObject, error) {
	return nil, errTasksNotBuilt
}

func (h *Handler) GetTask(context.Context, gen.GetTaskRequestObject) (gen.GetTaskResponseObject, error) {
	return nil, errTasksNotBuilt
}

func (h *Handler) UpdateTask(context.Context, gen.UpdateTaskRequestObject) (gen.UpdateTaskResponseObject, error) {
	return nil, errTasksNotBuilt
}

func (h *Handler) CompleteOccurrence(context.Context, gen.CompleteOccurrenceRequestObject) (gen.CompleteOccurrenceResponseObject, error) {
	return nil, errTasksNotBuilt
}

func (h *Handler) DiscardOccurrence(context.Context, gen.DiscardOccurrenceRequestObject) (gen.DiscardOccurrenceResponseObject, error) {
	return nil, errTasksNotBuilt
}

func (h *Handler) UndoOccurrence(context.Context, gen.UndoOccurrenceRequestObject) (gen.UndoOccurrenceResponseObject, error) {
	return nil, errTasksNotBuilt
}
