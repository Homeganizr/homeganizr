package handler

import (
	"context"
	"errors"
	"net/http"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store"
)

// OwnAccount is what the handler needs from the service that changes the
// signed-in member's own account.
type OwnAccount interface {
	// UpdateProfile changes the member's name and colour; nil keeps one.
	UpdateProfile(ctx context.Context, name, colour *string) (service.Me, error)
	ChangePassword(ctx context.Context, password, newPassword string) (service.SignedOutOthers, error)
	EmailChange(ctx context.Context) (store.EmailChange, bool, error)
	RequestEmailChange(ctx context.Context, password, email string) (store.EmailChange, error)
	CancelEmailChange(ctx context.Context) error
	ConfirmEmailChange(ctx context.Context, token, password string, client service.Client) error
	DeleteAccount(ctx context.Context, password string) error
	// HandOver makes another member the household's owner.
	HandOver(ctx context.Context, to uuid.UUID, password string) (service.Me, error)
}

const (
	codeColourTaken       = "colour_taken"
	codeEmailUnchanged    = "email_unchanged"
	codeEmailChangeLink   = "email_change_link_unusable"
	codeOwnerMustHandOver = "owner_must_hand_over"
	codeLastMember        = "last_member"
	codeAlreadyOwner      = "already_owner"
)

// WithOwnAccount gives the handler that service. It returns h.
func (h *Handler) WithOwnAccount(own OwnAccount) *Handler {
	h.ownAccount = own
	return h
}

func accountMailUnavailable(ctx context.Context) gen.AccountMailUnavailableJSONResponse {
	return gen.AccountMailUnavailableJSONResponse(refuse(ctx, refusal{
		status: http.StatusServiceUnavailable, code: codeUnavailable, id: i18n.ErrorAccountMailUnavailable,
	}))
}

func (h *Handler) UpdateMyProfile(ctx context.Context, req gen.UpdateMyProfileRequestObject) (gen.UpdateMyProfileResponseObject, error) {
	var body gen.UpdateMyProfileRequest
	if req.Body != nil {
		body = *req.Body
	}
	var colour *string
	if body.Colour != nil {
		c := string(*body.Colour)
		colour = &c
	}
	me, err := h.ownAccount.UpdateProfile(ctx, body.Name, colour)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.UpdateMyProfile200JSONResponse(meToAPI(me)), nil
	case errors.Is(err, service.ErrNoProfileChange), errors.Is(err, service.ErrInvalidColour):
		// The contract's validation refuses both (minProperties, the enum):
		// still a request that breaks the contract.
		return gen.UpdateMyProfile400JSONResponse(undecodableBody(ctx)), nil
	case errors.Is(err, service.ErrColourTaken):
		return gen.UpdateMyProfile409JSONResponse(refuse(ctx, refusal{
			status: http.StatusConflict, code: codeColourTaken, field: "/colour", id: i18n.ErrorColourTaken,
		})), nil
	case errors.Is(err, service.ErrMembersBusy):
		return gen.UpdateMyProfile503JSONResponse{MembersBusyJSONResponse: gen.MembersBusyJSONResponse(membersBusy(ctx))}, nil
	case errors.As(err, &tooMany):
		return gen.UpdateMyProfile429JSONResponse{TooManyRequestsJSONResponse: tooManyPlaces(ctx, tooMany)}, nil
	}
	if r, ok := identityRefusal(err); ok {
		return gen.UpdateMyProfile422JSONResponse(refuse(ctx, r)), nil
	}
	return nil, err
}

// ChangeMyPassword sets the member's new password and gives this device a new
// session: the answer sets the session cookie, and the devices cookie the
// pipeline writes.
func (h *Handler) ChangeMyPassword(ctx context.Context, req gen.ChangeMyPasswordRequestObject) (gen.ChangeMyPasswordResponseObject, error) {
	var body gen.ChangeMyPasswordRequest
	if req.Body != nil {
		body = *req.Body
	}
	out, err := h.ownAccount.ChangePassword(ctx, body.Password, body.NewPassword)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		cookie := h.cookies.IssueFor(out.Token, out.Remaining)
		return gen.ChangeMyPassword204Response{Headers: gen.ChangeMyPassword204ResponseHeaders{SetCookie: &cookie}}, nil
	case errors.Is(err, service.ErrWrongPassword):
		return gen.ChangeMyPassword422JSONResponse(refuse(ctx, wrongPassword())), nil
	case errors.Is(err, service.ErrPasswordTooShort):
		return gen.ChangeMyPassword422JSONResponse(refuse(ctx, refusal{
			status: http.StatusUnprocessableEntity, code: codePasswordTooShort, field: "/new_password", id: i18n.ErrorPasswordTooShort,
		})), nil
	case errors.Is(err, service.ErrPasswordTooLong):
		return gen.ChangeMyPassword400JSONResponse(undecodableBody(ctx)), nil
	case errors.Is(err, service.ErrAccountMailUnavailable):
		return gen.ChangeMyPassword503JSONResponse{AccountMailUnavailableJSONResponse: accountMailUnavailable(ctx)}, nil
	case errors.As(err, &tooMany):
		return gen.ChangeMyPassword429JSONResponse{TooManyRequestsOrAttemptsJSONResponse: tooManyAttempts(ctx, tooMany)}, nil
	}
	return nil, err
}

// accountChangeUnavailable is the 503 of a change that also needs its turn
// among the household's members or tasks.
func accountChangeUnavailable(ctx context.Context, err error) gen.AccountMailUnavailableJSONResponse {
	id := i18n.ErrorAccountMailUnavailable
	switch {
	case errors.Is(err, service.ErrMembersBusy):
		id = i18n.ErrorMembersBusy
	case errors.Is(err, service.ErrTasksBusy):
		id = i18n.ErrorTasksBusy
	}
	return gen.AccountMailUnavailableJSONResponse(refuse(ctx, refusal{status: http.StatusServiceUnavailable, code: codeUnavailable, id: id}))
}

// DeleteMyAccount removes the member who asks, and clears the session cookie
// as signing out does.
func (h *Handler) DeleteMyAccount(ctx context.Context, req gen.DeleteMyAccountRequestObject) (gen.DeleteMyAccountResponseObject, error) {
	var body gen.DeleteMyAccountRequest
	if req.Body != nil {
		body = *req.Body
	}
	err := h.ownAccount.DeleteAccount(ctx, body.Password)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		cookie := h.cookies.Clear()
		return gen.DeleteMyAccount204Response{Headers: gen.DeleteMyAccount204ResponseHeaders{SetCookie: &cookie}}, nil
	case errors.Is(err, service.ErrOwnerMustHandOver):
		return gen.DeleteMyAccount409JSONResponse(refuse(ctx, refusal{status: http.StatusConflict, code: codeOwnerMustHandOver, id: i18n.ErrorOwnerMustHandOver})), nil
	case errors.Is(err, service.ErrLastMember):
		return gen.DeleteMyAccount409JSONResponse(refuse(ctx, refusal{status: http.StatusConflict, code: codeLastMember, id: i18n.ErrorLastMember})), nil
	case errors.Is(err, service.ErrWrongPassword):
		return gen.DeleteMyAccount422JSONResponse(refuse(ctx, wrongPassword())), nil
	case errors.Is(err, service.ErrAccountMailUnavailable), errors.Is(err, service.ErrTasksBusy):
		return gen.DeleteMyAccount503JSONResponse{AccountMailUnavailableJSONResponse: accountChangeUnavailable(ctx, err)}, nil
	case errors.As(err, &tooMany):
		return gen.DeleteMyAccount429JSONResponse{TooManyRequestsOrAttemptsJSONResponse: tooManyAttempts(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) ChangeHouseholdOwner(ctx context.Context, req gen.ChangeHouseholdOwnerRequestObject) (gen.ChangeHouseholdOwnerResponseObject, error) {
	var body gen.ChangeHouseholdOwnerRequest
	if req.Body != nil {
		body = *req.Body
	}
	me, err := h.ownAccount.HandOver(ctx, body.MemberId, body.Password)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.ChangeHouseholdOwner200JSONResponse(meToAPI(me)), nil
	case errors.Is(err, service.ErrNotOwner):
		return gen.ChangeHouseholdOwner403JSONResponse(notOwner(ctx)), nil
	case errors.Is(err, service.ErrMemberNotFound):
		return gen.ChangeHouseholdOwner404JSONResponse(refuse(ctx, refusal{status: http.StatusNotFound, code: codeMemberNotFound, id: i18n.ErrorMemberNotFound})), nil
	case errors.Is(err, service.ErrAlreadyOwner):
		return gen.ChangeHouseholdOwner409JSONResponse(refuse(ctx, refusal{status: http.StatusConflict, code: codeAlreadyOwner, id: i18n.ErrorAlreadyOwner})), nil
	case errors.Is(err, service.ErrWrongPassword):
		return gen.ChangeHouseholdOwner422JSONResponse(refuse(ctx, wrongPassword())), nil
	case errors.Is(err, service.ErrAccountMailUnavailable), errors.Is(err, service.ErrMembersBusy):
		return gen.ChangeHouseholdOwner503JSONResponse{AccountMailUnavailableJSONResponse: accountChangeUnavailable(ctx, err)}, nil
	case errors.As(err, &tooMany):
		return gen.ChangeHouseholdOwner429JSONResponse{TooManyRequestsOrAttemptsJSONResponse: tooManyAttempts(ctx, tooMany)}, nil
	}
	return nil, err
}

func emailChangeToAPI(c store.EmailChange) gen.EmailChange {
	return gen.EmailChange{Email: c.Email, ExpiresAt: c.ExpiresAt}
}

func (h *Handler) GetMyEmailChange(ctx context.Context, _ gen.GetMyEmailChangeRequestObject) (gen.GetMyEmailChangeResponseObject, error) {
	change, waiting, err := h.ownAccount.EmailChange(ctx)
	if err != nil {
		return nil, err
	}
	var out gen.EmailChangeState
	if waiting {
		c := emailChangeToAPI(change)
		out.Waiting = &c
	}
	return gen.GetMyEmailChange200JSONResponse(out), nil
}

// RequestMyEmailChange answers 202 with what the member typed, whether or not
// the address can be used: nothing in the answer says it.
func (h *Handler) RequestMyEmailChange(ctx context.Context, req gen.RequestMyEmailChangeRequestObject) (gen.RequestMyEmailChangeResponseObject, error) {
	var body gen.RequestMyEmailChangeRequest
	if req.Body != nil {
		body = *req.Body
	}
	change, err := h.ownAccount.RequestEmailChange(ctx, body.Password, body.Email)
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.RequestMyEmailChange202JSONResponse(emailChangeToAPI(change)), nil
	case errors.Is(err, service.ErrWrongPassword):
		return gen.RequestMyEmailChange422JSONResponse(refuse(ctx, wrongPassword())), nil
	case errors.Is(err, service.ErrInvalidEmail):
		r, _ := identityRefusal(err)
		return gen.RequestMyEmailChange422JSONResponse(refuse(ctx, r)), nil
	case errors.Is(err, service.ErrEmailUnchanged):
		return gen.RequestMyEmailChange422JSONResponse(refuse(ctx, refusal{
			status: http.StatusUnprocessableEntity, code: codeEmailUnchanged, field: "/email", id: i18n.ErrorEmailUnchanged,
		})), nil
	case errors.Is(err, service.ErrAccountMailUnavailable):
		return gen.RequestMyEmailChange503JSONResponse{AccountMailUnavailableJSONResponse: accountMailUnavailable(ctx)}, nil
	case errors.As(err, &tooMany):
		return gen.RequestMyEmailChange429JSONResponse{TooManyRequestsOrAttemptsJSONResponse: tooManyAttempts(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) CancelMyEmailChange(ctx context.Context, _ gen.CancelMyEmailChangeRequestObject) (gen.CancelMyEmailChangeResponseObject, error) {
	if err := h.ownAccount.CancelEmailChange(ctx); err != nil {
		return nil, err
	}
	return gen.CancelMyEmailChange204Response{}, nil
}

// ConfirmEmailChange uses the link of a change of email. It signs nobody in.
func (h *Handler) ConfirmEmailChange(ctx context.Context, req gen.ConfirmEmailChangeRequestObject) (gen.ConfirmEmailChangeResponseObject, error) {
	var body gen.EmailConfirmation
	if req.Body != nil {
		body = *req.Body
	}
	err := h.ownAccount.ConfirmEmailChange(ctx, body.Token, body.Password, clientFrom(ctx))
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		return gen.ConfirmEmailChange204Response{}, nil
	case errors.Is(err, service.ErrWrongPassword):
		return gen.ConfirmEmailChange422JSONResponse(refuse(ctx, wrongPassword())), nil
	case errors.Is(err, service.ErrEmailChangeLink):
		return gen.ConfirmEmailChange410JSONResponse(refuse(ctx, refusal{
			status: http.StatusGone, code: codeEmailChangeLink, id: i18n.ErrorEmailChangeLink,
		})), nil
	case errors.Is(err, service.ErrAccountMailUnavailable), errors.Is(err, service.ErrMembersBusy):
		return gen.ConfirmEmailChange503JSONResponse{AccountMailUnavailableJSONResponse: accountMailUnavailable(ctx)}, nil
	case errors.As(err, &tooMany):
		r := refusal{status: http.StatusTooManyRequests, code: codeTooManyRequests, id: i18n.ErrorPasswordResetTooMany}
		if tooMany.Limit == service.LimitSignIn {
			r = refusal{status: http.StatusTooManyRequests, code: codeTooManyAttempts, id: i18n.ErrorTooManyAttempts}
		}
		return gen.ConfirmEmailChange429JSONResponse{
			Body: refuse(ctx, r), Headers: gen.ConfirmEmailChange429ResponseHeaders{RetryAfter: retryAfter(tooMany.RetryAfter)},
		}, nil
	}
	return nil, err
}
