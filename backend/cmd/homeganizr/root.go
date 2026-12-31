package main

import (
	"fmt"
	"log/slog"

	"github.com/spf13/cobra"

	"github.com/homeganizr/homeganizr/backend/internal/config"
	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

const (
	keyCommand = "command"
	keyConfig  = "config"
)

func newRootCmd(version string, level *slog.LevelVar) *cobra.Command {
	root := &cobra.Command{
		Use:           "homeganizr",
		Short:         "Homeganizr backend",
		SilenceUsage:  true,
		SilenceErrors: true,
	}
	config.AddFlags(root.PersistentFlags())
	root.AddCommand(
		newServeCmd(version, level),
		newMigrateCmd(level),
		newTwoStepOffCmd(level),
		newVersionCmd(version),
	)
	return root
}

// loadConfig reads the configuration, checks what the command needs
// (config.Config.ValidateServe or ValidateMigrate), applies its log level,
// and logs the effective configuration with its secrets masked
// (config.Config.LogValue).
func loadConfig(cmd *cobra.Command, level *slog.LevelVar, check func(config.Config) error) (config.Config, error) {
	cfg, err := config.Load(cmd.Flags())
	if err != nil {
		return config.Config{}, err
	}
	if err := check(cfg); err != nil {
		return config.Config{}, fmt.Errorf("invalid configuration: %w", err)
	}
	level.Set(cfg.Log.SlogLevel())
	ctx := cmd.Context()
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "configuration loaded",
		slog.String(keyCommand, cmd.CommandPath()), slog.Any(keyConfig, cfg))
	return cfg, nil
}
