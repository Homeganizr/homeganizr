package handler

import (
	"bytes"
	"context"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"os"
	"strings"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/blob"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// Pictures is what the handler needs from the picture service.
type Pictures interface {
	SetPlace(ctx context.Context, id uuid.UUID, file io.Reader) (store.Place, error)
	SetItem(ctx context.Context, id uuid.UUID, file io.Reader) (store.Item, error)
	RemovePlace(ctx context.Context, id uuid.UUID) error
	RemoveItem(ctx context.Context, id uuid.UUID) error
	Get(ctx context.Context, id uuid.UUID) (store.Picture, error)
	File(ctx context.Context, p store.Picture, size blob.Size) ([]byte, error)
}

// WithPictures gives the handler the picture service. It returns h.
func (h *Handler) WithPictures(pictures Pictures) *Handler {
	h.pictures = pictures
	return h
}

// Error codes of the picture operations (see the contract).
const (
	codePictureNotFound      = "picture_not_found"
	codeTooManyPictures      = "too_many_pictures"
	codePictureTooLarge      = "payload_too_large"
	codeUnsupportedPicture   = "unsupported_picture"
	codeUnreadablePicture    = "unreadable_picture"
	codePictureTooManyPixels = "picture_too_many_pixels"
	codeUploadInterrupted    = "upload_interrupted"
)

// pictureRefusals is the answer to each refusal of the picture service.
var pictureRefusals = []struct {
	err error
	refusal
}{
	{service.ErrPlaceNotFound, refusal{status: http.StatusNotFound, code: codePlaceNotFound, id: i18n.ErrorPlaceNotFound}},
	{service.ErrItemNotFound, refusal{status: http.StatusNotFound, code: codeItemNotFound, id: i18n.ErrorItemNotFound}},
	{service.ErrPictureNotFound, refusal{status: http.StatusNotFound, code: codePictureNotFound, id: i18n.ErrorPictureNotFound}},
	{service.ErrUploadInterrupted, refusal{status: http.StatusBadRequest, code: codeUploadInterrupted, id: i18n.ErrorUploadInterrupted}},
	{service.ErrPictureTooLarge, refusal{status: http.StatusRequestEntityTooLarge, code: codePictureTooLarge, id: i18n.ErrorPayloadTooLargePicture}},
	{service.ErrPictureUnsupported, refusal{status: http.StatusUnprocessableEntity, code: codeUnsupportedPicture, id: i18n.ErrorUnsupportedPicture}},
	{service.ErrPictureUnreadable, refusal{status: http.StatusUnprocessableEntity, code: codeUnreadablePicture, id: i18n.ErrorUnreadablePicture}},
	{service.ErrPictureTooBig, refusal{status: http.StatusUnprocessableEntity, code: codePictureTooManyPixels, id: i18n.ErrorPictureTooManyPixels}},
	{service.ErrPicturesBusy, refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorPicturesBusy}},
	{service.ErrPlacesBusy, refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorPicturesBusy}},
	{service.ErrPictureFiles, refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorPicturesBusy}},
}

// stoppedByServer reports whether the server gave the picture up, because no
// place came free or the file took too long, so that the client is there to be
// told. A read that fails cancels the request's context whoever caused it.
func stoppedByServer(ctx context.Context, err error) bool {
	if errors.Is(err, service.ErrPicturesBusy) {
		return true
	}
	return errors.Is(err, service.ErrUploadInterrupted) &&
		(errors.Is(err, os.ErrDeadlineExceeded) || !errors.Is(ctx.Err(), context.Canceled))
}

// refusePicture is the status and body of a refused request about a picture;
// status 0 for an error that is not a refusal, which goes up to the pipeline.
func refusePicture(ctx context.Context, err error) (int, gen.Error) {
	if ctx.Err() != nil && !stoppedByServer(ctx, err) {
		return 0, gen.Error{} // the request ended, which is why the work failed
	}
	var tooMany *service.TooManyPicturesError
	if errors.As(err, &tooMany) {
		return http.StatusConflict, refuse(ctx, refusal{
			status: http.StatusConflict, code: codeTooManyPictures, id: i18n.ErrorTooManyPictures, data: i18n.Data{"Max": tooMany.Max},
		})
	}
	if errors.Is(err, service.ErrPictureFiles) {
		// The member is only told to try again: the operator has to look.
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "the picture storage failed", observability.Err(err))
	}
	for _, r := range pictureRefusals {
		if errors.Is(err, r.err) {
			return r.status, refuse(ctx, r.refusal)
		}
	}
	return 0, gen.Error{}
}

func (h *Handler) SetPlacePicture(ctx context.Context, req gen.SetPlacePictureRequestObject) (gen.SetPlacePictureResponseObject, error) {
	place, err := h.pictures.SetPlace(ctx, req.PlaceId, req.Body)
	if err == nil {
		return gen.SetPlacePicture200JSONResponse(placeToAPI(place)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.SetPlacePicture429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refusePicture(ctx, err); status {
	case http.StatusBadRequest:
		return gen.SetPlacePicture400JSONResponse{UploadUnreadableJSONResponse: gen.UploadUnreadableJSONResponse(refused)}, nil
	case http.StatusNotFound:
		return gen.SetPlacePicture404JSONResponse{PlaceNotFoundJSONResponse: gen.PlaceNotFoundJSONResponse(refused)}, nil
	case http.StatusConflict:
		return gen.SetPlacePicture409JSONResponse{TooManyPicturesJSONResponse: gen.TooManyPicturesJSONResponse(refused)}, nil
	case http.StatusRequestEntityTooLarge:
		return gen.SetPlacePicture413JSONResponse{PictureTooLargeJSONResponse: gen.PictureTooLargeJSONResponse(refused)}, nil
	case http.StatusUnprocessableEntity:
		return gen.SetPlacePicture422JSONResponse{PictureRefusedJSONResponse: gen.PictureRefusedJSONResponse(refused)}, nil
	case http.StatusServiceUnavailable:
		return gen.SetPlacePicture503JSONResponse{PicturesBusyJSONResponse: gen.PicturesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) SetItemPicture(ctx context.Context, req gen.SetItemPictureRequestObject) (gen.SetItemPictureResponseObject, error) {
	item, err := h.pictures.SetItem(ctx, req.ItemId, req.Body)
	if err == nil {
		return gen.SetItemPicture200JSONResponse(itemToAPI(item)), nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.SetItemPicture429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refusePicture(ctx, err); status {
	case http.StatusBadRequest:
		return gen.SetItemPicture400JSONResponse{UploadUnreadableJSONResponse: gen.UploadUnreadableJSONResponse(refused)}, nil
	case http.StatusNotFound:
		return gen.SetItemPicture404JSONResponse{ItemNotFoundJSONResponse: gen.ItemNotFoundJSONResponse(refused)}, nil
	case http.StatusConflict:
		return gen.SetItemPicture409JSONResponse{TooManyPicturesJSONResponse: gen.TooManyPicturesJSONResponse(refused)}, nil
	case http.StatusRequestEntityTooLarge:
		return gen.SetItemPicture413JSONResponse{PictureTooLargeJSONResponse: gen.PictureTooLargeJSONResponse(refused)}, nil
	case http.StatusUnprocessableEntity:
		return gen.SetItemPicture422JSONResponse{PictureRefusedJSONResponse: gen.PictureRefusedJSONResponse(refused)}, nil
	case http.StatusServiceUnavailable:
		return gen.SetItemPicture503JSONResponse{PicturesBusyJSONResponse: gen.PicturesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) RemovePlacePicture(ctx context.Context, req gen.RemovePlacePictureRequestObject) (gen.RemovePlacePictureResponseObject, error) {
	err := h.pictures.RemovePlace(ctx, req.PlaceId)
	if err == nil {
		return gen.RemovePlacePicture204Response{}, nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.RemovePlacePicture429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refusePicture(ctx, err); status {
	case http.StatusNotFound:
		return gen.RemovePlacePicture404JSONResponse{PlaceNotFoundJSONResponse: gen.PlaceNotFoundJSONResponse(refused)}, nil
	case http.StatusServiceUnavailable:
		return gen.RemovePlacePicture503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

func (h *Handler) RemoveItemPicture(ctx context.Context, req gen.RemoveItemPictureRequestObject) (gen.RemoveItemPictureResponseObject, error) {
	err := h.pictures.RemoveItem(ctx, req.ItemId)
	if err == nil {
		return gen.RemoveItemPicture204Response{}, nil
	}
	var tooMany *service.TooManyError
	if errors.As(err, &tooMany) {
		return gen.RemoveItemPicture429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	switch status, refused := refusePicture(ctx, err); status {
	case http.StatusNotFound:
		return gen.RemoveItemPicture404JSONResponse{ItemNotFoundJSONResponse: gen.ItemNotFoundJSONResponse(refused)}, nil
	case http.StatusServiceUnavailable:
		return gen.RemoveItemPicture503JSONResponse{PlacesBusyJSONResponse: gen.PlacesBusyJSONResponse(refused)}, nil
	}
	return nil, err
}

const (
	// pictureCache lets the browser of one person keep the file, and makes it
	// ask again each time: the checks run before each view. A shared cache
	// keeps nothing.
	pictureCache = "private, no-cache"
	// picturePolicy: should a browser ever take the file for a page, it runs
	// and loads nothing.
	picturePolicy = "default-src 'none'; sandbox"
)

// GetPicture answers with a file the server wrote itself. Its type is fixed,
// and never taken from the file.
func (h *Handler) GetPicture(ctx context.Context, req gen.GetPictureRequestObject) (gen.GetPictureResponseObject, error) {
	size := blob.Large
	if req.Params.Size != nil && *req.Params.Size == gen.GetPictureParamsSize(blob.Small) {
		size = blob.Small
	}
	p, err := h.pictures.Get(ctx, req.PictureId)
	if err != nil {
		return refuseGetPicture(ctx, err)
	}
	// A picture never changes: a new one has another id.
	tag := `"` + p.ID.String() + "-" + string(size) + `"`
	if holdsTag(orZero(req.Params.IfNoneMatch), tag) {
		return gen.GetPicture304Response{Headers: gen.GetPicture304ResponseHeaders{CacheControl: pictureCache, ETag: tag}}, nil
	}
	content, err := h.pictures.File(ctx, p, size)
	if err != nil {
		return refuseGetPicture(ctx, err)
	}
	return gen.GetPicture200ImagejpegResponse{
		Body: bytes.NewReader(content), ContentLength: int64(len(content)),
		Headers: gen.GetPicture200ResponseHeaders{
			CacheControl: pictureCache, ETag: tag, XContentTypeOptions: "nosniff", ContentSecurityPolicy: picturePolicy,
			ContentDisposition: `inline; filename="picture.jpg"`, CrossOriginResourcePolicy: "same-origin",
		},
	}, nil
}

func refuseGetPicture(ctx context.Context, err error) (gen.GetPictureResponseObject, error) {
	if errors.Is(err, service.ErrPictureFiles) && ctx.Err() == nil {
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "the picture storage failed", observability.Err(err))
		return gen.GetPicture503JSONResponse(refuse(ctx, refusal{
			status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorPicturesUnread,
		})), nil
	}
	if status, refused := refusePicture(ctx, err); status == http.StatusNotFound {
		return gen.GetPicture404JSONResponse(refused), nil
	}
	return nil, err
}

// holdsTag reports whether an If-None-Match header names the tag. A proxy that
// compresses may have made it a weak one.
func holdsTag(header, tag string) bool {
	for sent := range strings.SplitSeq(header, ",") {
		if sent = strings.TrimSpace(sent); sent == "*" || strings.TrimPrefix(sent, "W/") == tag {
			return true
		}
	}
	return false
}

// pictureToAPI is absent for a thing that has no picture.
func pictureToAPI(p *store.Picture) *gen.Picture {
	if p == nil {
		return nil
	}
	return &gen.Picture{Id: p.ID, Width: p.Width, Height: p.Height}
}
