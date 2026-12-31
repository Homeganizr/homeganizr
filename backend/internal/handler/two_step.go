package handler

import (
	"context"
	"errors"
	"net/http"
	"time"

	"github.com/google/uuid"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// TwoStep is what the handler needs from the service of two-step sign-in.
type TwoStep interface {
	State(ctx context.Context) (service.TwoStepState, error)
	Start(ctx context.Context, password string) (service.TwoStepSetup, error)
	Confirm(ctx context.Context, code string) ([]string, error)
	TurnOff(ctx context.Context, password, code string) error
	ReplaceRecoveryCodes(ctx context.Context, password, code string) ([]string, error)
	TurnOffFor(ctx context.Context, memberID uuid.UUID, password string) error
}

// Error codes of two-step sign-in (see the contract).
const (
	codeSecondStepOver   = "second_step_over"
	codeWrongCode        = "wrong_code"
	codeTwoStepOn        = "two_step_on"
	codeTwoStepOff       = "two_step_off"
	codeTwoStepSetupOver = "two_step_setup_over"
	codeOwnTwoStep       = "own_two_step"
)

// WithTwoStep gives the handler the service. It returns h.
func (h *Handler) WithTwoStep(twoStep TwoStep) *Handler {
	h.twoStep = twoStep
	return h
}

// secondStep is the answer to a right password that a code has to follow, and
// the cookie that ties it to this browser.
func (h *Handler) secondStep(ctx context.Context, s *service.SecondStep) (gen.SecondStep, string) {
	return gen.SecondStep{
		Code: gen.SecondStepNeeded, Message: i18n.RenderContext(ctx, i18n.SecondStepNeeded, nil), Proof: s.Proof, ExpiresAt: s.ExpiresAt,
	}, h.cookies.IssueSecondStep(s.Cookie, service.SecondStepLifetime)
}

// CompleteSignIn takes the code of a member who gave their password, and signs
// this browser in.
func (h *Handler) CompleteSignIn(ctx context.Context, req gen.CompleteSignInRequestObject) (gen.CompleteSignInResponseObject, error) {
	var body gen.CompleteSignInRequest
	if req.Body != nil {
		body = *req.Body
	}
	signedIn, err := h.accounts.CompleteSignIn(ctx, body.Proof, body.Code, clientFrom(ctx))
	var tooMany *service.TooManyError
	switch {
	case err == nil:
		cookie := h.cookies.Issue(signedIn.Token)
		return gen.CompleteSignIn200JSONResponse{Body: meToAPI(signedIn.Me), Headers: gen.CompleteSignIn200ResponseHeaders{SetCookie: &cookie}}, nil
	case errors.Is(err, service.ErrSecondStepOver):
		return gen.CompleteSignIn410JSONResponse(refuse(ctx, refusal{status: http.StatusGone, code: codeSecondStepOver, id: i18n.ErrorSecondStepOver})), nil
	case errors.Is(err, service.ErrWrongCode):
		return gen.CompleteSignIn422JSONResponse(refuse(ctx, wrongCode())), nil
	case errors.As(err, &tooMany):
		return gen.CompleteSignIn429JSONResponse{
			Body:    refuse(ctx, refusal{status: http.StatusTooManyRequests, code: codeTooManyAttempts, id: i18n.ErrorTooManyAttempts}),
			Headers: gen.CompleteSignIn429ResponseHeaders{RetryAfter: retryAfter(tooMany.RetryAfter)},
		}, nil
	}
	return nil, err
}

func wrongCode() refusal {
	return refusal{status: http.StatusUnprocessableEntity, code: codeWrongCode, field: "/code", id: i18n.ErrorWrongCode}
}

// twoStepRefusal is the answer to a change of two-step sign-in that is refused
// for its state (409), or for the password or the code (422).
func twoStepRefusal(err error) (refusal, bool) {
	switch {
	case errors.Is(err, service.ErrTwoStepOn):
		return refusal{status: http.StatusConflict, code: codeTwoStepOn, id: i18n.ErrorTwoStepOn}, true
	case errors.Is(err, service.ErrTwoStepOff):
		return refusal{status: http.StatusConflict, code: codeTwoStepOff, id: i18n.ErrorTwoStepOff}, true
	case errors.Is(err, service.ErrTwoStepSetupOver):
		return refusal{status: http.StatusConflict, code: codeTwoStepSetupOver, id: i18n.ErrorTwoStepSetupOver}, true
	case errors.Is(err, service.ErrOwnTwoStep):
		return refusal{status: http.StatusConflict, code: codeOwnTwoStep, id: i18n.ErrorOwnTwoStep}, true
	case errors.Is(err, service.ErrWrongPassword):
		return wrongPassword(), true
	case errors.Is(err, service.ErrWrongCode):
		return wrongCode(), true
	}
	return refusal{}, false
}

func (h *Handler) GetMyTwoStep(ctx context.Context, _ gen.GetMyTwoStepRequestObject) (gen.GetMyTwoStepResponseObject, error) {
	state, err := h.twoStep.State(ctx)
	if err != nil {
		return nil, err
	}
	out := gen.TwoStep{Enabled: state.On}
	if state.On {
		out.RecoveryCodesLeft = &state.RecoveryCodesLeft
	}
	return gen.GetMyTwoStep200JSONResponse(out), nil
}

func (h *Handler) StartMyTwoStep(ctx context.Context, req gen.StartMyTwoStepRequestObject) (gen.StartMyTwoStepResponseObject, error) {
	var body gen.StartMyTwoStepRequest
	if req.Body != nil {
		body = *req.Body
	}
	setup, err := h.twoStep.Start(ctx, body.Password)
	if err == nil {
		return gen.StartMyTwoStep200JSONResponse{Secret: setup.Secret, Uri: setup.URI, ExpiresAt: setup.ExpiresAt.UTC().Truncate(time.Second)}, nil
	}
	if r, ok := twoStepRefusal(err); ok {
		if r.status == http.StatusConflict {
			return gen.StartMyTwoStep409JSONResponse(refuse(ctx, r)), nil
		}
		return gen.StartMyTwoStep422JSONResponse(refuse(ctx, r)), nil
	}
	if tooMany := (*service.TooManyError)(nil); errors.As(err, &tooMany) {
		return gen.StartMyTwoStep429JSONResponse{TooManyRequestsOrAttemptsJSONResponse: tooManyAttempts(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) ConfirmMyTwoStep(ctx context.Context, req gen.ConfirmMyTwoStepRequestObject) (gen.ConfirmMyTwoStepResponseObject, error) {
	var body gen.ConfirmMyTwoStepRequest
	if req.Body != nil {
		body = *req.Body
	}
	codes, err := h.twoStep.Confirm(ctx, body.Code)
	if err == nil {
		return gen.ConfirmMyTwoStep200JSONResponse{RecoveryCodes: codes}, nil
	}
	if r, ok := twoStepRefusal(err); ok {
		if r.status == http.StatusConflict {
			return gen.ConfirmMyTwoStep409JSONResponse(refuse(ctx, r)), nil
		}
		return gen.ConfirmMyTwoStep422JSONResponse(refuse(ctx, r)), nil
	}
	if tooMany := (*service.TooManyError)(nil); errors.As(err, &tooMany) {
		return gen.ConfirmMyTwoStep429JSONResponse{TooManyRequestsOrAttemptsJSONResponse: tooManyAttempts(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) TurnOffMyTwoStep(ctx context.Context, req gen.TurnOffMyTwoStepRequestObject) (gen.TurnOffMyTwoStepResponseObject, error) {
	var body gen.TwoStepProofRequest
	if req.Body != nil {
		body = *req.Body
	}
	err := h.twoStep.TurnOff(ctx, body.Password, body.Code)
	if err == nil {
		return gen.TurnOffMyTwoStep204Response{}, nil
	}
	if r, ok := twoStepRefusal(err); ok {
		if r.status == http.StatusConflict {
			return gen.TurnOffMyTwoStep409JSONResponse(refuse(ctx, r)), nil
		}
		return gen.TurnOffMyTwoStep422JSONResponse(refuse(ctx, r)), nil
	}
	if tooMany := (*service.TooManyError)(nil); errors.As(err, &tooMany) {
		return gen.TurnOffMyTwoStep429JSONResponse{TooManyRequestsOrAttemptsJSONResponse: tooManyAttempts(ctx, tooMany)}, nil
	}
	return nil, err
}

func (h *Handler) ReplaceMyRecoveryCodes(ctx context.Context, req gen.ReplaceMyRecoveryCodesRequestObject) (gen.ReplaceMyRecoveryCodesResponseObject, error) {
	var body gen.TwoStepProofRequest
	if req.Body != nil {
		body = *req.Body
	}
	codes, err := h.twoStep.ReplaceRecoveryCodes(ctx, body.Password, body.Code)
	if err == nil {
		return gen.ReplaceMyRecoveryCodes200JSONResponse{RecoveryCodes: codes}, nil
	}
	if r, ok := twoStepRefusal(err); ok {
		if r.status == http.StatusConflict {
			return gen.ReplaceMyRecoveryCodes409JSONResponse(refuse(ctx, r)), nil
		}
		return gen.ReplaceMyRecoveryCodes422JSONResponse(refuse(ctx, r)), nil
	}
	if tooMany := (*service.TooManyError)(nil); errors.As(err, &tooMany) {
		return gen.ReplaceMyRecoveryCodes429JSONResponse{TooManyRequestsOrAttemptsJSONResponse: tooManyAttempts(ctx, tooMany)}, nil
	}
	return nil, err
}

// TurnOffMemberTwoStep is the owner's reset of another member's.
func (h *Handler) TurnOffMemberTwoStep(ctx context.Context, req gen.TurnOffMemberTwoStepRequestObject) (gen.TurnOffMemberTwoStepResponseObject, error) {
	var body gen.TurnOffMemberTwoStepRequest
	if req.Body != nil {
		body = *req.Body
	}
	err := h.twoStep.TurnOffFor(ctx, req.MemberId, body.Password)
	switch {
	case err == nil:
		return gen.TurnOffMemberTwoStep204Response{}, nil
	case errors.Is(err, service.ErrNotOwner):
		return gen.TurnOffMemberTwoStep403JSONResponse(notOwner(ctx)), nil
	case errors.Is(err, service.ErrMemberNotFound):
		return gen.TurnOffMemberTwoStep404JSONResponse(refuse(ctx, refusal{status: http.StatusNotFound, code: codeMemberNotFound, id: i18n.ErrorMemberNotFound})), nil
	}
	if r, ok := twoStepRefusal(err); ok {
		if r.status == http.StatusConflict {
			return gen.TurnOffMemberTwoStep409JSONResponse(refuse(ctx, r)), nil
		}
		return gen.TurnOffMemberTwoStep422JSONResponse(refuse(ctx, r)), nil
	}
	if tooMany := (*service.TooManyError)(nil); errors.As(err, &tooMany) {
		return gen.TurnOffMemberTwoStep429JSONResponse{TooManyRequestsOrAttemptsJSONResponse: tooManyAttempts(ctx, tooMany)}, nil
	}
	return nil, err
}
