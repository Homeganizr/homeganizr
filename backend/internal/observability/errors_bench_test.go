package observability_test

import (
	"context"
	"errors"
	"fmt"
	"testing"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

// A typical failure: our wrapping over a library sentinel.
var errBenchOwnChain = fmt.Errorf("open pool: %w", fmt.Errorf("ping database: %w", context.DeadlineExceeded))

// A library error wrapped once by our code.
var errBenchForeign = fmt.Errorf("ping database: %w", errors.New("library failure"))

func BenchmarkErrOwnChain(b *testing.B) {
	b.ReportAllocs()
	for b.Loop() {
		_ = observability.Err(errBenchOwnChain)
	}
}

func BenchmarkErrForeignWrap(b *testing.B) {
	b.ReportAllocs()
	for b.Loop() {
		_ = observability.Err(errBenchForeign)
	}
}
