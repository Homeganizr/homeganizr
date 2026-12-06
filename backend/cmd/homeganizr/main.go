// Command homeganizr is the Homeganizr backend.
package main

import (
	"context"
	"errors"
	"log/slog"
	"os"
	"os/signal"
	"syscall"
	// The time zone database is built in, so a household's time zone loads
	// on an image without one (the container is distroless).
	_ "time/tzdata"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
)

// version is set at build time with -ldflags "-X main.version=...".
var version = "dev"

const keySignal = "signal"

func main() {
	os.Exit(run())
}

// run executes the command line and returns the exit code. A failure is
// logged here, once, with its whole error chain.
func run() int {
	// Info until the configuration is loaded and says otherwise (log.level).
	level := new(slog.LevelVar)
	logger := observability.NewLogger(os.Stdout, level)
	// Third-party code that logs through slog's default logger, or through
	// the standard library's log package, ends up in the same JSON stream.
	slog.SetDefault(logger)

	// Root context: carries the logger, cancelled on SIGINT/SIGTERM, passed
	// down through Cobra.
	ctx, cancel := context.WithCancel(observability.WithLogger(context.Background(), logger))
	defer cancel()
	stopWatching := watchSignals(ctx, cancel)
	defer stopWatching()

	return exitCode(ctx, logger, newRootCmd(version, level).ExecuteContext(ctx))
}

// exitCode logs how the command ended and returns the exit code. A failure is
// logged once at Error. Ctrl-C while the startup check waits for the database
// is a clean stop, not a failure: nothing was started.
func exitCode(ctx context.Context, logger *slog.Logger, err error) int {
	switch {
	case err == nil:
		return 0
	case errors.Is(err, postgres.ErrInterrupted):
		logger.LogAttrs(ctx, slog.LevelInfo, "start-up interrupted")
		return 0
	default:
		logger.LogAttrs(ctx, slog.LevelError, "command failed", observability.Err(err))
		return 1
	}
}

// watchSignals cancels the root context on the first SIGINT or SIGTERM, and
// logs which one arrived. After it, default handling is restored: a second
// Ctrl-C kills the process instead of being absorbed during shutdown. The
// returned function stops the watcher and waits for it.
func watchSignals(ctx context.Context, cancel context.CancelFunc) func() {
	logger := observability.FromContext(ctx)
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, os.Interrupt, syscall.SIGTERM)
	done := make(chan struct{})
	go func() {
		defer close(done)
		logger.LogAttrs(ctx, slog.LevelDebug, "signal watcher started")
		select {
		case s := <-signals:
			logger.LogAttrs(ctx, slog.LevelInfo, "shutdown signal received", slog.String(keySignal, s.String()))
			signal.Stop(signals)
			cancel()
		case <-ctx.Done():
		}
		logger.LogAttrs(ctx, slog.LevelDebug, "signal watcher stopped")
	}()
	return func() {
		signal.Stop(signals)
		cancel()
		<-done
	}
}
