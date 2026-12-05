// Command homeganizr is the Homeganizr backend.
package main

import (
	"context"
	"log/slog"
	"os"
	"os/signal"
	"syscall"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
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

	if err := newRootCmd(version, level).ExecuteContext(ctx); err != nil {
		logger.LogAttrs(ctx, slog.LevelError, "command failed", observability.Err(err))
		return 1
	}
	return 0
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
