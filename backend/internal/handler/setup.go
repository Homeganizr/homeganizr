package handler

import (
	"context"
	"errors"
	"net/http"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// Setup is what the handler needs from the first run.
type Setup interface {
	Waiting(ctx context.Context) error
	SetUp(ctx context.Context, in service.FirstRun) (service.SignedIn, error)
}

// WithSetup gives the handler the first run. It returns h.
func (h *Handler) WithSetup(setup Setup) *Handler {
	h.setup = setup
	return h
}

const (
	codeNotFound       = "not_found"
	codeWrongSetupCode = "wrong_setup_code"
)

// noSetup is the answer of an address that does not exist (api.NotFound).
func noSetup(ctx context.Context) gen.NoSetupJSONResponse {
	return gen.NoSetupJSONResponse(refuse(ctx, refusal{status: http.StatusNotFound, code: codeNotFound, id: i18n.ErrorNotFoundPath}))
}

// GetSetup says whether the server waits for its first run.
func (h *Handler) GetSetup(ctx context.Context, _ gen.GetSetupRequestObject) (gen.GetSetupResponseObject, error) {
	err := h.setup.Waiting(ctx)
	if errors.Is(err, service.ErrSetupDone) {
		return gen.GetSetup404JSONResponse{NoSetupJSONResponse: noSetup(ctx)}, nil
	}
	if err != nil {
		return nil, err
	}
	return gen.GetSetup204Response{}, nil
}

// SetUpHousehold creates the server's household and signs its owner in.
func (h *Handler) SetUpHousehold(ctx context.Context, req gen.SetUpHouseholdRequestObject) (gen.SetUpHouseholdResponseObject, error) {
	var body gen.SetupRequest
	if req.Body != nil {
		body = *req.Body
	}
	signedIn, err := h.setup.SetUp(ctx, service.FirstRun{
		Code: body.Code, Name: body.Name, Email: body.Email, Password: body.Password,
		TimeZone: body.TimeZone, Language: string(body.Language), Client: clientFrom(ctx),
	})
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		observability.WithHouseholdID(ctx, signedIn.Me.Household.ID.String())
		cookie := h.cookies.Issue(signedIn.Token)
		return gen.SetUpHousehold201JSONResponse{Body: meToAPI(signedIn.Me), Headers: gen.SetUpHousehold201ResponseHeaders{SetCookie: &cookie}}, nil
	case errors.Is(err, service.ErrSetupDone):
		return gen.SetUpHousehold404JSONResponse{NoSetupJSONResponse: noSetup(ctx)}, nil
	case errors.Is(err, service.ErrWrongSetupCode):
		return gen.SetUpHousehold422JSONResponse(refuse(ctx, refusal{
			status: http.StatusUnprocessableEntity, code: codeWrongSetupCode, field: "/code", id: i18n.ErrorWrongSetupCode,
		})), nil
	case errors.As(err, &tooMany):
		return gen.SetUpHousehold429JSONResponse{
			Body:    refuse(ctx, refusal{status: http.StatusTooManyRequests, code: codeTooManyAttempts, id: i18n.ErrorTooManyAttempts}),
			Headers: gen.SetUpHousehold429ResponseHeaders{RetryAfter: retryAfter(tooMany.RetryAfter)},
		}, nil
	}
	if r, ok := identityRefusal(err); ok {
		if r.status == http.StatusBadRequest {
			return gen.SetUpHousehold400JSONResponse(refuse(ctx, r)), nil
		}
		return gen.SetUpHousehold422JSONResponse(refuse(ctx, r)), nil
	}
	return nil, err
}
