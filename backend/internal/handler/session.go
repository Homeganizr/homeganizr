package handler

import (
	"context"
	"errors"
	"math"
	"net/http"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/clientaddr"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// Accounts is what the handler needs from the account service.
type Accounts interface {
	CreationOpen() bool
	CreateHousehold(ctx context.Context, in service.NewHousehold) (service.SignedIn, error)
	SignIn(ctx context.Context, email, password string, client service.Client) (service.SignedIn, error)
	SignOut(ctx context.Context) error
	Me(ctx context.Context) (service.Me, error)
	UpdateLanguage(ctx context.Context, language string) (service.Me, error)
}

// SessionCookies writes the session cookie (api.SessionCookie): the operations
// that start and end a session set it, as the contract says.
type SessionCookies interface {
	Issue(token string) string
	Clear() string
}

// Error codes of the account operations (see the contract).
const (
	codeHouseholdCreationClosed = "household_creation_closed"
	codeEmailInUse              = "email_in_use"
	codePasswordTooShort        = "password_too_short"
	codeInvalidName             = "invalid_name"
	codeInvalidEmail            = "invalid_email"
	codeInvalidTimeZone         = "invalid_time_zone"
	codeInvalidCredentials      = "invalid_credentials"
	codeTooManyAttempts         = "too_many_attempts"
	codeTooManyRequests         = "too_many_requests"
)

// refusal is an answer to a request a rule refuses: its status, code,
// message and the field it is about. It is logged once, as a Warn, with the
// English text as the reason, never a value from the request.
type refusal struct {
	status int
	code   string
	field  string
	id     i18n.MessageID
	data   i18n.Data
}

// refuse logs r and returns its Error body, in the request's language.
func refuse(ctx context.Context, r refusal) gen.Error {
	observability.Refused(ctx, r.status, r.code, r.field, i18n.Render(i18n.English, r.id, r.data))
	return gen.Error{Code: r.code, Message: i18n.RenderContext(ctx, r.id, r.data)}
}

// retryAfter is a wait in whole seconds, rounded up, at least one.
func retryAfter(d time.Duration) *int {
	s := max(1, int(math.Ceil(d.Seconds())))
	return &s
}

// GetHouseholdCreation tells the sign-in screen whether to offer creating a
// household.
func (h *Handler) GetHouseholdCreation(_ context.Context, _ gen.GetHouseholdCreationRequestObject) (gen.GetHouseholdCreationResponseObject, error) {
	return gen.GetHouseholdCreation200JSONResponse{Open: h.accounts.CreationOpen()}, nil
}

// RequestHouseholdConfirmation is unavailable until the confirmation service is wired.
func (h *Handler) RequestHouseholdConfirmation(ctx context.Context, _ gen.RequestHouseholdConfirmationRequestObject) (gen.RequestHouseholdConfirmationResponseObject, error) {
	return gen.RequestHouseholdConfirmation503JSONResponse{ConfirmationUnavailableJSONResponse: gen.ConfirmationUnavailableJSONResponse{
		Code: codeUnavailable, Message: i18n.RenderContext(ctx, i18n.ErrorUnavailableDependency, nil),
	}}, nil
}

// ConfirmHousehold is unavailable until the confirmation service is wired.
func (h *Handler) ConfirmHousehold(ctx context.Context, _ gen.ConfirmHouseholdRequestObject) (gen.ConfirmHouseholdResponseObject, error) {
	return gen.ConfirmHousehold503JSONResponse{ConfirmationUnavailableJSONResponse: gen.ConfirmationUnavailableJSONResponse{
		Code: codeUnavailable, Message: i18n.RenderContext(ctx, i18n.ErrorUnavailableDependency, nil),
	}}, nil
}

// CreateHousehold creates a household and its first member, and signs them
// in.
func (h *Handler) CreateHousehold(ctx context.Context, req gen.CreateHouseholdRequestObject) (gen.CreateHouseholdResponseObject, error) {
	var body gen.CreateHouseholdRequest
	if req.Body != nil {
		body = *req.Body
	}
	addr := clientaddr.From(ctx)
	signedIn, err := h.accounts.CreateHousehold(ctx, service.NewHousehold{
		Name:     body.Name,
		Email:    body.Email,
		Password: body.Password,
		TimeZone: body.TimeZone,
		Language: i18n.Language(ctx).String(),
		Client:   service.Client{Address: clientaddr.Key(addr), Network: clientaddr.NetworkKey(addr)},
	})
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		// The request is identified now: its request line carries the id.
		observability.WithHouseholdID(ctx, signedIn.Me.Household.ID.String())
		cookie := h.cookies.Issue(signedIn.Token)
		return gen.CreateHousehold201JSONResponse{Body: meToAPI(signedIn.Me), Headers: gen.CreateHousehold201ResponseHeaders{SetCookie: &cookie}}, nil
	case errors.Is(err, service.ErrCreationClosed):
		return gen.CreateHousehold403JSONResponse(refuse(ctx, refusal{status: http.StatusForbidden, code: codeHouseholdCreationClosed, id: i18n.ErrorHouseholdCreationClosed})), nil
	case errors.Is(err, service.ErrInvalidName):
		return gen.CreateHousehold422JSONResponse(refuse(ctx, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidName, field: "/name", id: i18n.ErrorInvalidNameBlank})), nil
	case errors.Is(err, service.ErrNameUnusable):
		return gen.CreateHousehold422JSONResponse(refuse(ctx, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidName, field: "/name", id: i18n.ErrorInvalidNameCharacters})), nil
	case errors.Is(err, service.ErrInvalidEmail):
		return gen.CreateHousehold422JSONResponse(refuse(ctx, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidEmail, field: "/email", id: i18n.ErrorInvalidEmailShape})), nil
	case errors.Is(err, service.ErrPasswordTooLong):
		return gen.CreateHousehold400JSONResponse(refuse(ctx, refusal{
			status: http.StatusBadRequest, code: codeInvalidRequest, field: "/password",
			id: i18n.ErrorContractBodyFieldUnsatisfied, data: i18n.Data{"Field": "/password", "Keyword": "maxLength"},
		})), nil
	case errors.Is(err, service.ErrPasswordTooShort):
		return gen.CreateHousehold422JSONResponse(refuse(ctx, refusal{status: http.StatusUnprocessableEntity, code: codePasswordTooShort, field: "/password", id: i18n.ErrorPasswordTooShort})), nil
	case errors.Is(err, service.ErrInvalidTimeZone):
		return gen.CreateHousehold422JSONResponse(refuse(ctx, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidTimeZone, field: "/time_zone", id: i18n.ErrorInvalidTimeZone})), nil
	case errors.Is(err, service.ErrEmailInUse):
		return gen.CreateHousehold409JSONResponse(refuse(ctx, refusal{status: http.StatusConflict, code: codeEmailInUse, field: "/email", id: i18n.ErrorEmailInUse})), nil
	case errors.As(err, &tooMany):
		return gen.CreateHousehold429JSONResponse{TooManyRequestsJSONResponse: gen.TooManyRequestsJSONResponse{
			Body:    refuse(ctx, refusal{status: http.StatusTooManyRequests, code: codeTooManyRequests, id: i18n.ErrorTooManyRequests}),
			Headers: gen.TooManyRequestsResponseHeaders{RetryAfter: retryAfter(tooMany.RetryAfter)},
		}}, nil
	}
	return nil, err
}

// SignIn signs a member in with their email and password.
func (h *Handler) SignIn(ctx context.Context, req gen.SignInRequestObject) (gen.SignInResponseObject, error) {
	var body gen.SignInRequest
	if req.Body != nil {
		body = *req.Body
	}
	addr := clientaddr.From(ctx)
	signedIn, err := h.accounts.SignIn(ctx, body.Email, body.Password, service.Client{Address: clientaddr.Key(addr), Network: clientaddr.NetworkKey(addr)})
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		observability.WithHouseholdID(ctx, signedIn.Me.Household.ID.String())
		cookie := h.cookies.Issue(signedIn.Token)
		return gen.SignIn200JSONResponse{Body: meToAPI(signedIn.Me), Headers: gen.SignIn200ResponseHeaders{SetCookie: &cookie}}, nil
	case errors.Is(err, service.ErrInvalidCredentials):
		return gen.SignIn401JSONResponse(refuse(ctx, refusal{status: http.StatusUnauthorized, code: codeInvalidCredentials, id: i18n.ErrorInvalidCredentials})), nil
	case errors.Is(err, service.ErrInvalidEmail):
		return gen.SignIn422JSONResponse(refuse(ctx, refusal{status: http.StatusUnprocessableEntity, code: codeInvalidEmail, field: "/email", id: i18n.ErrorInvalidEmailShape})), nil
	case errors.As(err, &tooMany):
		return gen.SignIn429JSONResponse{
			Body:    refuse(ctx, refusal{status: http.StatusTooManyRequests, code: codeTooManyAttempts, id: i18n.ErrorTooManyAttempts}),
			Headers: gen.SignIn429ResponseHeaders{RetryAfter: retryAfter(tooMany.RetryAfter)},
		}, nil
	}
	return nil, err
}

// SignOut ends this device's session, if any, and clears the cookie.
func (h *Handler) SignOut(ctx context.Context, _ gen.SignOutRequestObject) (gen.SignOutResponseObject, error) {
	if err := h.accounts.SignOut(ctx); err != nil {
		return nil, err
	}
	cookie := h.cookies.Clear()
	return gen.SignOut204Response{Headers: gen.SignOut204ResponseHeaders{SetCookie: &cookie}}, nil
}

// GetMe returns the signed-in member and their household.
func (h *Handler) GetMe(ctx context.Context, _ gen.GetMeRequestObject) (gen.GetMeResponseObject, error) {
	me, err := h.accounts.Me(ctx)
	if err != nil {
		return nil, err
	}
	return gen.GetMe200JSONResponse(meToAPI(me)), nil
}

// UpdateMe saves the signed-in member's language.
func (h *Handler) UpdateMe(ctx context.Context, req gen.UpdateMeRequestObject) (gen.UpdateMeResponseObject, error) {
	var body gen.UpdateMeRequest
	if req.Body != nil {
		body = *req.Body
	}
	me, err := h.accounts.UpdateLanguage(ctx, string(body.Language))
	if err != nil {
		return nil, err
	}
	return gen.UpdateMe200JSONResponse(meToAPI(me)), nil
}

func meToAPI(me service.Me) gen.Me {
	return gen.Me{
		Member: gen.Member{
			Id:       me.Member.ID,
			Name:     me.Member.Name,
			Email:    me.Email,
			Colour:   gen.MemberColour(me.Member.Colour),
			Language: gen.Language(me.Member.Language),
			Owner:    me.Member.Owner,
		},
		Household: gen.Household{Id: me.Household.ID, TimeZone: me.Household.TimeZone},
	}
}
