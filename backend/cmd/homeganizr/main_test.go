package main

import (
	"context"
	"errors"
	"fmt"
	"testing"

	"github.com/stretchr/testify/assert"

	"github.com/homeganizr/homeganizr/backend/internal/logtest"
	"github.com/homeganizr/homeganizr/backend/internal/store/postgres"
)

// Ctrl-C while the startup check waits for the database is a clean stop:
// one Info line saying start-up was interrupted, no Error, exit code 0.
func TestInterruptedStartupIsNotAFailure(t *testing.T) {
	t.Parallel()
	logger, rec := logtest.New(t)
	err := fmt.Errorf("open database: ping database: %w after 3 attempts: %w", postgres.ErrInterrupted, context.Canceled)

	code := exitCode(t.Context(), logger, err)

	assert.Equal(t, 0, code)
	rec.One("start-up interrupted")
	assert.Empty(t, rec.AtLevel("ERROR"))
	assert.NotContains(t, rec.Text(), "gave up")
}

func TestFailedCommandIsLoggedOnceAtError(t *testing.T) {
	t.Parallel()
	logger, rec := logtest.New(t)

	code := exitCode(t.Context(), logger, errors.New("boom"))

	assert.Equal(t, 1, code)
	assert.Len(t, rec.AtLevel("ERROR"), 1)
	rec.One("command failed")
}

func TestSuccessLogsNothing(t *testing.T) {
	t.Parallel()
	logger, rec := logtest.New(t)
	assert.Equal(t, 0, exitCode(t.Context(), logger, nil))
	assert.Empty(t, rec.Lines())
}
