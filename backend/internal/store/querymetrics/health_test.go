package querymetrics_test

import (
	"context"
	"errors"
	"testing"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/store/querymetrics"
)

type fakeRepo struct{ err error }

func (f fakeRepo) Ping(context.Context) error { return f.err }

// samples returns the histogram sample count per "repository/method/outcome".
func samples(t *testing.T, reg *prometheus.Registry) map[string]uint64 {
	t.Helper()
	families, err := reg.Gather()
	require.NoError(t, err)
	out := map[string]uint64{}
	for _, f := range families {
		if f.GetName() != "homeganizr_repository_call_duration_seconds" {
			continue
		}
		for _, m := range f.GetMetric() {
			labels := map[string]string{}
			for _, l := range m.GetLabel() {
				labels[l.GetName()] = l.GetValue()
			}
			out[labels["repository"]+"/"+labels["method"]+"/"+labels["outcome"]] = m.GetHistogram().GetSampleCount()
		}
	}
	return out
}

func TestRecordsOutcomeAndPassesResultsThrough(t *testing.T) {
	boom := errors.New("down")
	reg := prometheus.NewRegistry()

	require.NoError(t, querymetrics.NewHealthRepository(fakeRepo{}, reg).Ping(t.Context()))
	err := querymetrics.NewHealthRepository(fakeRepo{err: boom}, reg).Ping(t.Context())
	assert.Same(t, boom, err, "the error is returned unchanged")
	_ = querymetrics.NewHealthRepository(fakeRepo{err: boom}, reg).Ping(t.Context())

	assert.Equal(t, map[string]uint64{"health/Ping/ok": 1, "health/Ping/error": 2}, samples(t, reg))
}

func TestWrappersShareCollectorsOnOneRegisterer(t *testing.T) {
	reg := prometheus.NewRegistry()
	require.NotPanics(t, func() {
		querymetrics.NewHealthRepository(fakeRepo{}, reg)
		querymetrics.NewHealthRepository(fakeRepo{}, reg)
	})
}

func TestNilRegistererIsAllowed(t *testing.T) {
	assert.NoError(t, querymetrics.NewHealthRepository(fakeRepo{}, nil).Ping(t.Context()))
}
