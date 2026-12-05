// Command homeganizr is the Homeganizr backend.
package main

import (
	"context"
	"log/slog"
	"os"
	"os/signal"
	"syscall"
)

// version is set at build time with -ldflags "-X main.version=...".
var version = "dev"

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	slog.SetDefault(logger)

	// Root context: cancelled on SIGINT/SIGTERM, passed down through Cobra.
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	err := newRootCmd(version, logger).ExecuteContext(ctx)
	stop()
	if err != nil {
		logger.Error("fatal", "error", err)
		os.Exit(1)
	}
}
