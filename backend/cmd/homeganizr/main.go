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
	// Once the first signal arrives, restore default handling: a second
	// Ctrl-C then kills the process instead of being absorbed during shutdown.
	go func() {
		<-ctx.Done()
		stop()
	}()
	err := newRootCmd(version, logger).ExecuteContext(ctx)
	stop()
	if err != nil {
		logger.Error("fatal", "error", err)
		os.Exit(1)
	}
}
