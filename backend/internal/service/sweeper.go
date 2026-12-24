package service

import (
	"context"
	"log/slog"
	"time"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// Log keys of the sweep's line.
const (
	keySweptSessions = "swept_sessions"
	keySweptResets   = "swept_password_resets"
	keySweptDevices  = "swept_devices"
)

// SweepResult is what one sweep deleted.
type SweepResult struct {
	Sessions, PasswordResets, Devices int64
}

// sweepBatch is how many rows the database deletes at once at most (password
// reset links and devices): fewer means that none is left.
const sweepBatch = 1000

// Sweep deletes expired sessions and password reset links, and the devices
// unused for DeviceLifetime. Rows that another transaction holds are passed
// over, so the sweep never waits; a later run deletes any that are left.
func (s *AccountService) Sweep(ctx context.Context) (SweepResult, error) {
	var r SweepResult
	err := s.IdentityTx.Do(ctx, func(ctx context.Context) error {
		var err error
		r.Sessions, err = s.Sessions.DeleteExpired(ctx)
		return err
	})
	if err != nil {
		return SweepResult{}, err
	}
	if s.PasswordResets != nil {
		if r.PasswordResets, err = s.sweepInBatches(ctx, s.PasswordResets.DeleteExpired); err != nil {
			return SweepResult{}, err
		}
	}
	if s.Devices != nil {
		if r.Devices, err = s.sweepInBatches(ctx, s.Devices.DeleteStale); err != nil {
			return SweepResult{}, err
		}
	}
	return r, nil
}

// sweepInBatches runs deleteBatch, each time in its own transaction, until
// nothing is left to delete, and says how many rows went.
func (s *AccountService) sweepInBatches(ctx context.Context, deleteBatch func(ctx context.Context) (int64, error)) (int64, error) {
	var total int64
	for {
		var n int64
		err := s.IdentityTx.Do(ctx, func(ctx context.Context) error {
			var err error
			n, err = deleteBatch(ctx)
			return err
		})
		if err != nil {
			return 0, err
		}
		total += n
		if n < sweepBatch {
			return total, nil
		}
	}
}

// Sweeper runs the account service's sweep once at start and then every
// interval, until ctx is cancelled.
type Sweeper struct {
	Accounts *AccountService
	Interval time.Duration
}

// Run sweeps until ctx is cancelled. A sweep that deleted something is
// logged at Info with what it deleted, one that found nothing at Debug, and
// a failed one at Error; the next tick tries again.
func (w Sweeper) Run(ctx context.Context) {
	log := observability.FromContext(ctx)
	log.LogAttrs(ctx, slog.LevelDebug, "sweeper started", observability.Millis(observability.KeyIntervalMS, w.Interval))
	defer log.LogAttrs(ctx, slog.LevelDebug, "sweeper stopped")
	ticker := time.NewTicker(w.Interval)
	defer ticker.Stop()
	for {
		// A panic ends this sweep alone: the next tick sweeps again.
		observability.Guard(ctx, func() { w.sweepOnce(ctx) })
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

func (w Sweeper) sweepOnce(ctx context.Context) {
	log := observability.FromContext(ctx)
	r, err := w.Accounts.Sweep(ctx)
	switch {
	case ctx.Err() != nil:
		// Stopping: whatever failed, failed because of it.
	case err != nil:
		log.LogAttrs(ctx, slog.LevelError, "sweeping expired sessions failed", observability.Err(err))
	default:
		level := slog.LevelDebug
		if r.Sessions+r.PasswordResets+r.Devices > 0 {
			level = slog.LevelInfo
		}
		log.LogAttrs(ctx, level, "expired sessions swept",
			slog.Int64(keySweptSessions, r.Sessions), slog.Int64(keySweptResets, r.PasswordResets), slog.Int64(keySweptDevices, r.Devices))
	}
}
