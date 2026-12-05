package main

import (
	"github.com/spf13/cobra"

	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/migrate"
)

func newMigrateCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "migrate",
		Short: "Run database migrations",
	}
	for _, a := range []struct {
		action migrate.Action
		short  string
	}{
		{migrate.Up, "Apply all pending migrations"},
		{migrate.Down, "Revert the latest migration"},
		{migrate.Status, "Show migration status"},
	} {
		cmd.AddCommand(&cobra.Command{
			Use:   string(a.action),
			Short: a.short,
			Args:  cobra.NoArgs,
			RunE: func(c *cobra.Command, _ []string) error {
				cfg, err := config.Load(c.Flags())
				if err != nil {
					return err
				}
				return migrate.Run(c.Context(), cfg.DatabaseURL, a.action, c.OutOrStdout())
			},
		})
	}
	return cmd
}
