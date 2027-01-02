// Package handler implements the generated strict server interface.
package handler

import (
	"context"
	"errors"
	"log/slog"

	"github.com/homeganizr/homeganizr/backend/internal/api/gen"
	"github.com/homeganizr/homeganizr/backend/internal/appversion"
	"github.com/homeganizr/homeganizr/backend/internal/i18n"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/service"
)

// HealthChecker is what the handler needs from the health service.
type HealthChecker interface {
	Check(ctx context.Context) (service.HealthStatus, error)
}

type Handler struct {
	health      HealthChecker
	schedules   SchedulePreviewer
	accounts    Accounts
	cookies     SessionCookies
	live        Live
	setup       Setup
	places      Places
	items       Items
	pictures    Pictures
	tasks       Tasks
	members     Members
	membership  Membership
	devices     Devices
	agents      Agents
	connections Connections
	households  Households
	ownAccount  OwnAccount
	twoStep     TwoStep
	// passwordResets is the forgotten password flow; nil answers 503.
	passwordResets PasswordResets
}

var _ gen.StrictServerInterface = (*Handler)(nil)

func New(health HealthChecker, schedules SchedulePreviewer, accounts Accounts, cookies SessionCookies) *Handler {
	return &Handler{health: health, schedules: schedules, accounts: accounts, cookies: cookies}
}

func (h *Handler) GetHealth(ctx context.Context, _ gen.GetHealthRequestObject) (gen.GetHealthResponseObject, error) {
	st, err := h.health.Check(ctx)
	if err != nil && errors.Is(ctx.Err(), context.Canceled) {
		// The client went away: not the database's health. The pipeline
		// records it (api.ResponseError).
		return nil, err
	}
	if err != nil {
		// Handled here: the service and the repositories return the error
		// without logging it.
		observability.FromContext(ctx).LogAttrs(ctx, slog.LevelError, "health check failed", observability.Err(err))
		return gen.GetHealth503JSONResponse{Code: "unavailable", Message: i18n.RenderContext(ctx, i18n.ErrorUnavailableDependency, nil)}, nil
	}
	return gen.GetHealth200JSONResponse{
		Status: gen.Ok, Version: st.Version, MinimumAppVersion: appversion.Minimum,
		RecommendedAppVersion: new(appversion.Recommended), Demo: demoState(st.Demo),
	}, nil
}

// demoState is nil on a normal server: the answer then has no demo at all.
func demoState(d *service.DemoState) *gen.Demo {
	if d == nil {
		return nil
	}
	out := &gen.Demo{Kind: gen.DemoStore, ResetsAt: d.ResetsAt}
	if d.Public {
		out.Kind = gen.DemoPublic
	}
	if d.SignIn != nil {
		out.SignIn = &gen.DemoSignIn{Email: d.SignIn.Email, Password: d.SignIn.Password}
	}
	return out
}
