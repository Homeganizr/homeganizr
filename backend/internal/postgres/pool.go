package postgres

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// PoolConfig is the explicit shape of the application's connection pool.
type PoolConfig struct {
	MaxConns        int32
	MaxConnLifetime time.Duration
	// StatementTimeout is statement_timeout on every connection.
	StatementTimeout time.Duration
	// IdleInTransactionTimeout is idle_in_transaction_session_timeout on every
	// connection: a transaction left open is ended by the server.
	IdleInTransactionTimeout time.Duration
	// PingTimeout bounds the startup check, retries and connection included,
	// so that an unroutable host stops the process instead of hanging it.
	// Zero means DefaultPingTimeout.
	PingTimeout time.Duration
}

// DefaultPingTimeout is the startup check's bound when PingTimeout is zero.
const DefaultPingTimeout = 10 * time.Second

// Retry delays of the startup check: the first retry waits firstRetry, each
// next one twice as long, up to maxRetry.
const (
	firstRetry = 250 * time.Millisecond
	maxRetry   = 2 * time.Second
)

// Keys of the pool lines.
const (
	keyMaxConns         = "max_conns"
	keyMaxConnLifetime  = "max_conn_lifetime"
	keyStatementTimeout = "statement_timeout"
	keyIdleInTxTimeout  = "idle_in_transaction_timeout"
	keyRetryInMS        = "retry_in_ms"
	keyApplicationName  = "application_name"
	applicationName     = "homeganizr"
)

// NewPool opens the pool and checks that the database answers, so that a
// wrong URL or password stops the process at startup instead of failing the
// first request. The check retries while the database is unreachable (it may
// still be starting) or answers that it is starting or shutting down, within
// PingTimeout; any other answer that is an error (a wrong password, a missing
// database, too many connections) is not retried. The DSN is never logged.
func NewPool(ctx context.Context, databaseURL string, c PoolConfig) (*pgxpool.Pool, error) {
	cfg, err := pgxpool.ParseConfig(databaseURL)
	if err != nil {
		return nil, fmt.Errorf("parse database url: %w", err)
	}
	cfg.MaxConns = c.MaxConns
	cfg.MaxConnLifetime = c.MaxConnLifetime
	if cfg.ConnConfig.RuntimeParams == nil {
		cfg.ConnConfig.RuntimeParams = map[string]string{}
	}
	cfg.ConnConfig.RuntimeParams["statement_timeout"] = strconv.FormatInt(c.StatementTimeout.Milliseconds(), 10)
	cfg.ConnConfig.RuntimeParams["idle_in_transaction_session_timeout"] = strconv.FormatInt(c.IdleInTransactionTimeout.Milliseconds(), 10)
	cfg.ConnConfig.RuntimeParams["application_name"] = applicationName
	// pg_temp is searched last, so a temporary table cannot shadow a real one
	// for the unqualified queries the app runs.
	cfg.ConnConfig.RuntimeParams["search_path"] = "public, pg_temp"

	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		return nil, fmt.Errorf("open pool: %w", err)
	}
	pingTimeout := c.PingTimeout
	if pingTimeout <= 0 {
		pingTimeout = DefaultPingTimeout
	}
	attempts, err := ping(ctx, pool, pingTimeout)
	if err != nil {
		pool.Close()
		// Returned, not logged: the caller that gives up logs it once.
		return nil, err
	}
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "database pool connected",
		slog.Int(keyMaxConns, int(c.MaxConns)),
		slog.String(keyMaxConnLifetime, c.MaxConnLifetime.String()),
		slog.String(keyStatementTimeout, c.StatementTimeout.String()),
		slog.String(keyIdleInTxTimeout, c.IdleInTransactionTimeout.String()),
		slog.String(keyApplicationName, applicationName),
		slog.Int(observability.KeyAttempt, attempts),
	)
	return pool, nil
}

// ErrInterrupted is wrapped by the startup check's error when the caller
// cancelled it (Ctrl-C), as opposed to the check giving up. The error also
// wraps context.Canceled.
var ErrInterrupted = errors.New("database startup check interrupted")

// SQLSTATE codes of a database that is starting up or shutting down: the
// answer is an error, but waiting fixes it, so the startup check retries it.
var retriedCodes = map[string]bool{
	"57P03": true, // cannot_connect_now: starting up or in recovery
	"57P01": true, // admin_shutdown
	"57P02": true, // crash_shutdown
}

// ping checks the database until it answers, it answers with an error that
// waiting does not fix, timeout passes, or the caller cancels. It returns the
// number of attempts made.
func ping(parent context.Context, pool *pgxpool.Pool, timeout time.Duration) (int, error) {
	log := observability.FromContext(parent)
	ctx, cancel := context.WithTimeout(parent, timeout)
	defer cancel()
	wait := firstRetry
	stop := func(attempt int, err error) (int, error) {
		if parent.Err() != nil {
			return attempt, fmt.Errorf("ping database: %w after %d attempts: %w", ErrInterrupted, attempt, context.Cause(parent))
		}
		return attempt, fmt.Errorf("ping database: gave up after %d attempts in %s: %w", attempt, timeout, err)
	}
	for attempt := 1; ; attempt++ {
		log.LogAttrs(ctx, slog.LevelDebug, "database ping attempt", slog.Int(observability.KeyAttempt, attempt))
		err := pool.Ping(ctx)
		if err == nil {
			return attempt, nil
		}
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && !retriedCodes[pgErr.Code] {
			return attempt, fmt.Errorf("ping database: %w", err)
		}
		if ctx.Err() != nil {
			return stop(attempt, err)
		}
		// pgconn's errors name the host, the user and the database, never
		// the password.
		log.LogAttrs(ctx, slog.LevelWarn, "database ping failed, retrying",
			slog.Int(observability.KeyAttempt, attempt), observability.Millis(keyRetryInMS, wait), observability.Err(err))
		select {
		case <-ctx.Done():
			return stop(attempt, err)
		case <-time.After(wait):
		}
		wait = min(2*wait, maxRetry)
	}
}

// ClosePool closes the pool, waiting for the connections in use, and logs it.
func ClosePool(ctx context.Context, pool *pgxpool.Pool) {
	pool.Close()
	observability.FromContext(ctx).LogAttrs(ctx, slog.LevelInfo, "database pool closed")
}
