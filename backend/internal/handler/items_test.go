package handler_test

import (
	"context"
	"encoding/json"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/handler"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// stubItems answers Get with what it holds; nothing else is called.
type stubItems struct {
	handler.Items
	item service.ItemDetail
	err  error
}

func (s stubItems) Get(context.Context, uuid.UUID) (service.ItemDetail, error) { return s.item, s.err }

func TestGetItemAnswers(t *testing.T) {
	ctx, _ := logtest.Context(t, t.Context())
	item := store.Item{ID: uuid.New(), PlaceID: uuid.New(), Name: "Filter"}
	get := func(s stubItems) (gen.GetItemResponseObject, string) {
		t.Helper()
		resp, err := handler.New(nil, nil, nil, nil).WithItems(s).GetItem(ctx, gen.GetItemRequestObject{ItemId: item.ID})
		require.NoError(t, err)
		raw, err := json.Marshal(resp)
		require.NoError(t, err)
		return resp, string(raw)
	}
	bare := `"id":"` + item.ID.String() + `","place_id":"` + item.PlaceID.String() + `","name":"Filter"`

	_, raw := get(stubItems{item: service.ItemDetail{Item: item}})
	assert.JSONEq(t, `{`+bare+`,"tasks":[],"more_tasks":false}`, raw)

	id := uuid.New()
	date := schedule.Date{Year: 2026, Month: 12, Day: 9}
	_, raw = get(stubItems{item: service.ItemDetail{Item: item, MoreTasks: true, Tasks: []service.ItemTask{
		{ID: id, Title: "a", Next: service.NextOnListNow},
		{ID: id, Title: "b", Next: service.NextDate, Date: date},
		{ID: id, Title: "c", Paused: true},
	}}})
	assert.JSONEq(t, `{`+bare+`,"more_tasks":true,"tasks":[
		{"id":"`+id.String()+`","title":"a","paused":false,"next":"on_list_now"},
		{"id":"`+id.String()+`","title":"b","paused":false,"next":"date","next_date":"2026-12-09"},
		{"id":"`+id.String()+`","title":"c","paused":true}]}`, raw)

	resp, _ := get(stubItems{err: service.ErrTasksBusy})
	busy, ok := resp.(gen.GetItem503JSONResponse)
	require.True(t, ok)
	assert.Equal(t, i18n.Render(i18n.English, i18n.ErrorNowBusy, nil), busy.Message)
	resp, _ = get(stubItems{err: service.ErrItemNotFound})
	assert.IsType(t, gen.GetItem404JSONResponse{}, resp)
}

func TestATasksItemsAndPlacesAreMapped(t *testing.T) {
	ctx, _ := logtest.Context(t, t.Context())
	filter := uuid.New()
	for body, want := range map[string]*[]uuid.UUID{
		``:               nil,
		`,"item_ids":[]`: {},
		`,"item_ids":["` + filter.String() + `"]`: {filter},
	} {
		var in gen.TaskInput
		require.NoError(t, json.Unmarshal([]byte(`{"title":"t","schedule":{"kind":"oneOff","when":{"mode":"noDate"}}`+body+`}`), &in))
		var got service.TaskInput
		task := store.Task{Schedule: schedule.Schedule{Kind: schedule.OneOffKind, OneOff: schedule.OneOff{Mode: schedule.NoDate}}}
		_, err := tasksHandler(stubTasks{task: task, got: &got}).UpdateTask(ctx, gen.UpdateTaskRequestObject{Body: &in})
		require.NoError(t, err)
		assert.Equal(t, want, got.ItemIDs, body)
		// The places are told apart the same way: left out, emptied or a list.
		var places gen.TaskInput
		require.NoError(t, json.Unmarshal([]byte(`{"title":"t","schedule":{"kind":"oneOff","when":{"mode":"noDate"}}`+strings.Replace(body, "item_ids", "place_ids", 1)+`}`), &places))
		_, err = tasksHandler(stubTasks{task: task, got: &got}).UpdateTask(ctx, gen.UpdateTaskRequestObject{Body: &places})
		require.NoError(t, err)
		assert.Equal(t, want, got.PlaceIDs, body)
	}
}
