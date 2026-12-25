package handler

import (
	"context"
	"errors"
	"net/http"

	openapi_types "github.com/oapi-codegen/runtime/types"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/schedule"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Items is what the handler needs from the item service.
type Items interface {
	List(ctx context.Context, place uuid.UUID, cursor string, limit int) (items []store.Item, next string, err error)
	Get(ctx context.Context, id uuid.UUID) (service.ItemDetail, error)
	Create(ctx context.Context, item service.NewItem) (store.Item, error)
	Update(ctx context.Context, id uuid.UUID, edit service.ItemEdit) (store.Item, error)
	ChangeQuantity(ctx context.Context, id uuid.UUID, delta int) (store.Item, error)
	Move(ctx context.Context, id, place uuid.UUID) (store.Item, error)
	Delete(ctx context.Context, id uuid.UUID) error
	Search(ctx context.Context, text string) (found []service.Found, more bool, err error)
	Expiring(ctx context.Context) (today schedule.Date, items []service.LocatedItem, more bool, err error)
	Low(ctx context.Context) (items []service.LocatedItem, more bool, err error)
}

// WithItems gives the handler the item service. It returns h.
func (h *Handler) WithItems(items Items) *Handler {
	h.items = items
	return h
}

// Error codes of the item operations (see the contract). invalid_name,
// invalid_notes and place_not_found are shared.
const (
	codeInvalidExpiry         = "invalid_expiry"
	codeInvalidQuantityChange = "invalid_quantity_change"
	codeItemNotFound          = "item_not_found"
	codeNoQuantity            = "no_quantity"
	codeQuantityOutOfRange    = "quantity_out_of_range"
	codeTooManyItems          = "too_many_items"
)

// itemRefusals is the answer to each refusal of the item service.
var itemRefusals = []struct {
	err error
	refusal
}{
	{service.ErrItemNameBlank, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidName, field: "/name", id: i18n.ErrorInvalidItemNameBlank}},
	{service.ErrItemNameTooLong, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidName, field: "/name", id: i18n.ErrorInvalidItemNameTooLong}},
	{service.ErrItemNameUnusable, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidName, field: "/name", id: i18n.ErrorInvalidItemNameCharacters}},
	{service.ErrItemNotesTooLong, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidNotes, field: "/notes", id: i18n.ErrorInvalidNotesTooLong}},
	{service.ErrItemNotesUnusable, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidNotes, field: "/notes", id: i18n.ErrorInvalidNotesCharacters}},
	{service.ErrItemExpiry, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidExpiry, field: "/expires_on", id: i18n.ErrorInvalidExpiry}},
	{service.ErrItemPlaceNotFound, refusal{status: http.StatusUnprocessableEntity, code: codePlaceNotFound, field: "/place_id", id: i18n.ErrorParentNotFound}},
	{service.ErrNoQuantityChange, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidQuantityChange, field: "/delta", id: i18n.ErrorInvalidQuantityChange}},
	{service.ErrItemNotFound, refusal{status: http.StatusNotFound, code: codeItemNotFound, id: i18n.ErrorItemNotFound}},
	{service.ErrTooManyItems, refusal{status: http.StatusConflict, code: codeTooManyItems, id: i18n.ErrorTooManyItems}},
	{service.ErrNoQuantity, refusal{status: http.StatusConflict, code: codeNoQuantity, id: i18n.ErrorNoQuantity}},
	{service.ErrQuantityOutOfRange, refusal{status: http.StatusConflict, code: codeQuantityOutOfRange, field: "/delta", id: i18n.ErrorQuantityOutOfRange}},
	{service.ErrItemsBusy, refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorItemsBusy}},
	{service.ErrSearchBusy, refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorSearchBusy}},
}

// refuseItem is the status and body of a refused request about items; status
// 0 for an error that is not a refusal, which goes up to the pipeline.
func refuseItem(ctx context.Context, err error) (int, gen.Error) {
	for _, r := range itemRefusals {
		if errors.Is(err, r.err) {
			return r.status, refuse(ctx, r.refusal)
		}
	}
	return 0, gen.Error{}
}

func (h *Handler) ListItems(ctx context.Context, req gen.ListItemsRequestObject) (gen.ListItemsResponseObject, error) {
	limit := service.MaxItemsPage
	if req.Params.Limit != nil {
		limit = *req.Params.Limit
	}
	items, next, err := h.items.List(ctx, req.PlaceId, orZero(req.Params.Cursor), limit)
	if errors.Is(err, service.ErrItemCursor) {
		return gen.ListItems400JSONResponse(refuse(ctx, refusal{
			status: http.StatusBadRequest, code: codeInvalidRequest, field: "cursor",
			id: i18n.ErrorInvalidRequestNamedParameterUnread, data: i18n.Data{"Name": "cursor"},
		})), nil
	}
	if err != nil {
		if status, refused := refusePlace(ctx, err, ""); status == http.StatusNotFound {
			return gen.ListItems404JSONResponse{PlaceNotFoundJSONResponse: gen.PlaceNotFoundJSONResponse(refused)}, nil
		}
		return nil, err
	}
	out := gen.ListItems200JSONResponse{Items: make([]gen.ItemRow, len(items))} // [] and not null when empty
	if next != "" {
		out.NextCursor = &next
	}
	for i, item := range items {
		out.Items[i] = gen.ItemRow{
			Id: item.ID, PlaceId: item.PlaceID, Name: item.Name,
			Quantity: item.Quantity, Minimum: item.Minimum, ExpiresOn: optionalDateToAPI(item.ExpiresOn),
			Picture: pictureToAPI(item.Picture),
		}
	}
	return out, nil
}

func (h *Handler) GetItem(ctx context.Context, req gen.GetItemRequestObject) (gen.GetItemResponseObject, error) {
	item, err := h.items.Get(ctx, req.ItemId)
	if err == nil {
		return gen.GetItem200JSONResponse(itemDetailToAPI(item)), nil
	}
	if errors.Is(err, service.ErrTasksBusy) {
		r := refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorNowBusy}
		return gen.GetItem503JSONResponse{NowBusyJSONResponse: gen.NowBusyJSONResponse(refuse(ctx, r))}, nil
	}
	if status, refused := refuseItem(ctx, err); status == http.StatusNotFound {
		return gen.GetItem404JSONResponse{ItemNotFoundJSONResponse: gen.ItemNotFoundJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) CreateItem(ctx context.Context, req gen.CreateItemRequestObject) (gen.CreateItemResponseObject, error) {
	var body gen.CreateItemRequest
	if req.Body != nil {
		body = *req.Body
	}
	item, err := h.items.Create(ctx, service.NewItem{
		PlaceID: body.PlaceId, Name: body.Name, Notes: orZero(body.Notes),
		Quantity: body.Quantity, Minimum: body.Minimum, ExpiresOn: optionalDateFromAPI(body.ExpiresOn),
	})
	if err == nil {
		return gen.CreateItem201JSONResponse(itemToAPI(item)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.CreateItem429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refuseItem(ctx, err); status {
	case http.StatusConflict:
		return gen.CreateItem409JSONResponse(refused), nil
	case http.StatusUnprocessableEntity:
		return gen.CreateItem422JSONResponse{InvalidItemJSONResponse: gen.InvalidItemJSONResponse(refused)}, nil
	case http.StatusServiceUnavailable:
		return gen.CreateItem503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) UpdateItem(ctx context.Context, req gen.UpdateItemRequestObject) (gen.UpdateItemResponseObject, error) {
	var body gen.UpdateItemRequest
	if req.Body != nil {
		body = *req.Body
	}
	edit := service.ItemEdit{
		Name: body.Name, Notes: body.Notes, Quantity: body.Quantity, Minimum: body.Minimum,
		NoQuantity: orZero(body.NoQuantity), NoMinimum: orZero(body.NoMinimum), NoExpiry: orZero(body.NoExpiry),
	}
	if body.ExpiresOn != nil {
		expires := dateFromAPI(*body.ExpiresOn)
		edit.ExpiresOn = &expires
	}
	item, err := h.items.Update(ctx, req.ItemId, edit)
	if err == nil {
		return gen.UpdateItem200JSONResponse(itemToAPI(item)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.UpdateItem429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refuseItem(ctx, err); status {
	case http.StatusNotFound:
		return gen.UpdateItem404JSONResponse{ItemNotFoundJSONResponse: gen.ItemNotFoundJSONResponse(refused)}, nil
	case http.StatusUnprocessableEntity:
		return gen.UpdateItem422JSONResponse{InvalidItemJSONResponse: gen.InvalidItemJSONResponse(refused)}, nil
	case http.StatusServiceUnavailable:
		return gen.UpdateItem503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) MoveItem(ctx context.Context, req gen.MoveItemRequestObject) (gen.MoveItemResponseObject, error) {
	var body gen.MoveItemRequest
	if req.Body != nil {
		body = *req.Body
	}
	item, err := h.items.Move(ctx, req.ItemId, body.PlaceId)
	if err == nil {
		return gen.MoveItem200JSONResponse(itemToAPI(item)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.MoveItem429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refuseItem(ctx, err); status {
	case http.StatusNotFound:
		return gen.MoveItem404JSONResponse{ItemNotFoundJSONResponse: gen.ItemNotFoundJSONResponse(refused)}, nil
	case http.StatusUnprocessableEntity:
		return gen.MoveItem422JSONResponse(refused), nil
	case http.StatusServiceUnavailable:
		return gen.MoveItem503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) ChangeItemQuantity(ctx context.Context, req gen.ChangeItemQuantityRequestObject) (gen.ChangeItemQuantityResponseObject, error) {
	var body gen.ChangeItemQuantityRequest
	if req.Body != nil {
		body = *req.Body
	}
	item, err := h.items.ChangeQuantity(ctx, req.ItemId, body.Delta)
	if err == nil {
		return gen.ChangeItemQuantity200JSONResponse(itemToAPI(item)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.ChangeItemQuantity429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refuseItem(ctx, err); status {
	case http.StatusNotFound:
		return gen.ChangeItemQuantity404JSONResponse{ItemNotFoundJSONResponse: gen.ItemNotFoundJSONResponse(refused)}, nil
	case http.StatusConflict:
		return gen.ChangeItemQuantity409JSONResponse(refused), nil
	case http.StatusUnprocessableEntity:
		return gen.ChangeItemQuantity422JSONResponse(refused), nil
	case http.StatusServiceUnavailable:
		return gen.ChangeItemQuantity503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) DeleteItem(ctx context.Context, req gen.DeleteItemRequestObject) (gen.DeleteItemResponseObject, error) {
	err := h.items.Delete(ctx, req.ItemId)
	if err == nil {
		return gen.DeleteItem204Response{}, nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.DeleteItem429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refuseItem(ctx, err); status {
	case http.StatusNotFound:
		return gen.DeleteItem404JSONResponse{ItemNotFoundJSONResponse: gen.ItemNotFoundJSONResponse(refused)}, nil
	case http.StatusServiceUnavailable:
		return gen.DeleteItem503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) SearchThings(ctx context.Context, req gen.SearchThingsRequestObject) (gen.SearchThingsResponseObject, error) {
	found, more, err := h.items.Search(ctx, req.Params.Q)
	if err != nil {
		var tooMany *service.TooManyError
		if errors.As(err, &tooMany) {
			return gen.SearchThings429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
		}
		if status, refused := refuseItem(ctx, err); status == http.StatusServiceUnavailable {
			return gen.SearchThings503JSONResponse{SearchBusyJSONResponse: gen.SearchBusyJSONResponse(refused)}, nil
		}
		return nil, err
	}
	out := gen.SearchThings200JSONResponse{Results: make([]gen.SearchResult, len(found)), More: more}
	for i, f := range found {
		kind := gen.SearchResultKindItem
		if f.Kind == service.FoundPlace {
			kind = gen.SearchResultKindPlace
		}
		out.Results[i] = gen.SearchResult{Kind: kind, Id: f.ID, Name: f.Name, Path: pathToAPI(f.Path), Picture: pictureToAPI(f.Picture)}
	}
	return out, nil
}

func (h *Handler) ListExpiringItems(ctx context.Context, _ gen.ListExpiringItemsRequestObject) (gen.ListExpiringItemsResponseObject, error) {
	today, items, more, err := h.items.Expiring(ctx)
	if err != nil {
		return nil, err
	}
	return gen.ListExpiringItems200JSONResponse{Today: dateToAPI(today), Items: locatedItemsToAPI(items), More: more}, nil
}

func (h *Handler) ListLowItems(ctx context.Context, _ gen.ListLowItemsRequestObject) (gen.ListLowItemsResponseObject, error) {
	items, more, err := h.items.Low(ctx)
	if err != nil {
		return nil, err
	}
	return gen.ListLowItems200JSONResponse{Items: locatedItemsToAPI(items), More: more}, nil
}

// locatedItemsToAPI is [] and not null when empty.
func locatedItemsToAPI(items []service.LocatedItem) []gen.LocatedItem {
	out := make([]gen.LocatedItem, len(items))
	for i, item := range items {
		out[i] = gen.LocatedItem{
			Id: item.ID, PlaceId: item.PlaceID, Name: item.Name, Path: pathToAPI(item.Path),
			Quantity: item.Quantity, Minimum: item.Minimum, ExpiresOn: optionalDateToAPI(item.ExpiresOn),
			Picture: pictureToAPI(item.Picture),
		}
	}
	return out
}

func pathToAPI(places []store.Place) []gen.PathPlace {
	path := make([]gen.PathPlace, len(places))
	for i, p := range places {
		path[i] = gen.PathPlace{Id: p.ID, Name: p.Name}
	}
	return path
}

func itemToAPI(item store.Item) gen.Item {
	out := gen.Item{
		Id: item.ID, PlaceId: item.PlaceID, Name: item.Name,
		Quantity: item.Quantity, Minimum: item.Minimum, ExpiresOn: optionalDateToAPI(item.ExpiresOn),
		Picture: pictureToAPI(item.Picture),
	}
	if item.Notes != "" {
		out.Notes = &item.Notes
	}
	return out
}

// itemDetailToAPI is an item and the tasks that name it, [] when none does. A
// paused task carries nothing about when.
func itemDetailToAPI(d service.ItemDetail) gen.ItemDetail {
	item := itemToAPI(d.Item)
	out := gen.ItemDetail{
		Id: item.Id, PlaceId: item.PlaceId, Name: item.Name, Notes: item.Notes,
		Quantity: item.Quantity, Minimum: item.Minimum, ExpiresOn: item.ExpiresOn, Picture: item.Picture,
		Tasks: make([]gen.ItemTask, len(d.Tasks)), MoreTasks: d.MoreTasks,
	}
	for i, t := range d.Tasks {
		out.Tasks[i] = gen.ItemTask{Id: t.ID, Title: t.Title, Paused: t.Paused}
		if !t.Paused {
			next := nextToAPI(t.Next)
			out.Tasks[i].Next, out.Tasks[i].NextDate = &next, optionalDateToAPI(t.Date)
		}
	}
	return out
}

// optionalDateToAPI is absent for the zero date.
func optionalDateToAPI(d schedule.Date) *openapi_types.Date {
	if d.IsZero() {
		return nil
	}
	out := dateToAPI(d)
	return &out
}

// orZero is the value sent, or the zero value of a field left out.
func orZero[T any](v *T) T {
	if v == nil {
		var zero T
		return zero
	}
	return *v
}
