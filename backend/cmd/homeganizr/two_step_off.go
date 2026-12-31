package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/spf13/cobra"

	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/service"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
)

// newTwoStepOffCmd is the way back in for a member nobody else can help: the
// owner of the household who lost their phone and their recovery codes. Whoever
// can run it runs the server. It reads and writes the database alone.
func newTwoStepOffCmd(level *slog.LevelVar) *cobra.Command {
	return &cobra.Command{
		Use:   "two-step-off EMAIL",
		Short: "Turn off two-step sign-in for the member who signs in with EMAIL",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			cfg, err := loadConfig(cmd, level, config.Config.ValidateDatabase)
			if err != nil {
				return err
			}
			if err := twoStepOff(cmd.Context(), cfg, args[0]); err != nil {
				return err
			}
			// The command's output, for the person who ran it.
			_, err = fmt.Fprintln(cmd.OutOrStdout(), "Two-step sign-in is now off for this member. They sign in with their email and password, and can turn it on again on Me.") //nolint:forbidigo // the command's output
			return err
		},
	}
}

// twoStepOff opens the database and turns it off. Its errors say what is wrong
// without the email: they are logged.
func twoStepOff(ctx context.Context, cfg config.Config, email string) error {
	pool, err := openPool(ctx, cfg)
	if err != nil {
		return err
	}
	defer postgres.ClosePool(ctx, pool)
	accounts := service.NewAccountService(service.AccountDeps{
		Members: postgres.NewMemberRepository(), Credentials: postgres.NewCredentialRepository(), TwoStep: postgres.NewTwoStepRepository(),
		Tx: postgres.NewTransactor(pool), Now: time.Now,
	}, service.AccountConfig{})
	err = service.NewTwoStepService(accounts).TurnOffByCommand(ctx, email)
	switch {
	case errors.Is(err, service.ErrInvalidEmail):
		return errors.New("nothing changed: this is not an email address")
	case errors.Is(err, service.ErrMemberNotFound):
		return errors.New("nothing changed: no member signs in with this email")
	case errors.Is(err, service.ErrTwoStepOff):
		return errors.New("nothing changed: two-step sign-in is already off for this member")
	}
	return err
}
