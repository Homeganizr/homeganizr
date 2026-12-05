package main

import (
	"log/slog"

	"github.com/spf13/cobra"

	"github.com/homeganizr/homeganizr/backend/internal/config"
)

func newRootCmd(version string, logger *slog.Logger) *cobra.Command {
	root := &cobra.Command{
		Use:           "homeganizr",
		Short:         "Homeganizr backend",
		SilenceUsage:  true,
		SilenceErrors: true,
	}
	config.AddFlags(root.PersistentFlags())
	root.AddCommand(
		newServeCmd(version, logger),
		newMigrateCmd(),
		newVersionCmd(version),
	)
	return root
}
