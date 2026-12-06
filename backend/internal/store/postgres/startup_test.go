package postgres_test

import (
	"context"
	"net"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgproto3"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
)

// fakeServer accepts connections and answers every startup message with a
// FATAL error carrying code, as PostgreSQL does while it starts up, shuts
// down, or refuses a login. It returns its URL and the connection count.
func fakeServer(t *testing.T, code string) (string, *atomic.Int32) {
	t.Helper()
	var lc net.ListenConfig
	ln, err := lc.Listen(t.Context(), "tcp", "127.0.0.1:0")
	require.NoError(t, err)
	t.Cleanup(func() { _ = ln.Close() })
	var conns atomic.Int32
	go func() {
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			conns.Add(1)
			go func() {
				defer func() { _ = conn.Close() }()
				backend := pgproto3.NewBackend(conn, conn)
				if _, err := backend.ReceiveStartupMessage(); err != nil {
					return
				}
				backend.Send(&pgproto3.ErrorResponse{Severity: "FATAL", Code: code, Message: "refused by the fake server"})
				_ = backend.Flush()
			}()
		}
	}()
	return "postgres://u:pw-marker@" + ln.Addr().String() + "/db?sslmode=disable", &conns
}

// A database that is starting up or shutting down answers with an error,
// but waiting fixes it: those answers are retried like a refused connection.
func TestStartingOrStoppingDatabaseIsRetried(t *testing.T) {
	for _, code := range []string{"57P03", "57P01", "57P02"} {
		t.Run(code, func(t *testing.T) {
			url, conns := fakeServer(t, code)
			ctx, rec := logtest.Context(t, t.Context())
			cfg := poolCfg
			cfg.PingTimeout = 700 * time.Millisecond
			_, err := postgres.NewPool(ctx, url, cfg)
			require.Error(t, err)
			assert.GreaterOrEqual(t, conns.Load(), int32(2), "retried")
			assert.NotEmpty(t, rec.Find("database ping failed, retrying"))
			assert.Contains(t, err.Error(), "gave up after")
		})
	}
}

// Any other error answer is final: a wrong password, an unknown database,
// too many connections.
func TestOtherErrorAnswersAreNotRetried(t *testing.T) {
	for _, code := range []string{"28P01", "3D000", "53300"} {
		t.Run(code, func(t *testing.T) {
			url, conns := fakeServer(t, code)
			ctx, rec := logtest.Context(t, t.Context())
			cfg := poolCfg
			cfg.PingTimeout = 2 * time.Second
			_, err := postgres.NewPool(ctx, url, cfg)
			require.Error(t, err)
			assert.Equal(t, int32(1), conns.Load(), "not retried")
			assert.Empty(t, rec.Find("database ping failed, retrying"))
		})
	}
}

// Ctrl-C during the startup check is an interruption, not a failure: the
// error is context.Canceled and does not say the check gave up.
func TestCancellingTheStartupCheckIsAnInterruption(t *testing.T) {
	url, _ := fakeServer(t, "57P03")
	ctx, cancel := context.WithCancel(t.Context())
	time.AfterFunc(300*time.Millisecond, cancel)
	_, err := postgres.NewPool(ctx, url, poolCfg)
	require.Error(t, err)
	assert.ErrorIs(t, err, context.Canceled)
	assert.ErrorIs(t, err, postgres.ErrInterrupted)
	assert.NotContains(t, err.Error(), "gave up")
}
