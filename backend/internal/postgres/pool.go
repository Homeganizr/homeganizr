package postgres

import (
	"context"
	"fmt"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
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
	// PingTimeout bounds the startup ping, connection included, so that an
	// unroutable host stops the process instead of hanging it. Zero means
	// DefaultPingTimeout.
	PingTimeout time.Duration
}

// DefaultPingTimeout is the startup ping's bound when PingTimeout is zero.
const DefaultPingTimeout = 10 * time.Second

// NewPool opens the pool and pings the database, so that a wrong URL or
// password stops the process at startup instead of failing the first request.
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
	cfg.ConnConfig.RuntimeParams["application_name"] = "homeganizr"

	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		return nil, fmt.Errorf("open pool: %w", err)
	}
	pingTimeout := c.PingTimeout
	if pingTimeout <= 0 {
		pingTimeout = DefaultPingTimeout
	}
	pingCtx, cancel := context.WithTimeout(ctx, pingTimeout)
	defer cancel()
	if err := pool.Ping(pingCtx); err != nil {
		pool.Close()
		return nil, fmt.Errorf("ping database: %w", err)
	}
	return pool, nil
}
