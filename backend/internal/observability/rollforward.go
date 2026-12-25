package observability

import (
	"time"

	"github.com/prometheus/client_golang/prometheus"
)

// RollForwardMetrics records aggregate results of the background job.
type RollForwardMetrics struct {
	duration              prometheus.Histogram
	handled, busy, failed prometheus.Counter
}

func NewRollForwardMetrics(reg prometheus.Registerer) *RollForwardMetrics {
	duration := prometheus.NewHistogram(prometheus.HistogramOpts{
		Name:    "homeganizr_roll_forward_run_duration_seconds",
		Help:    "Elapsed time of completed roll-forward job runs in seconds.",
		Buckets: []float64{0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2, 5, 10, 30, 60, 120},
	})
	runs := prometheus.NewCounterVec(prometheus.CounterOpts{
		Name: "homeganizr_roll_forward_runs_total",
		Help: "Roll-forward job runs that found the tasks due, by outcome.",
	}, []string{"outcome"})
	reg.MustRegister(duration, runs)
	return &RollForwardMetrics{
		duration: duration,
		handled:  runs.WithLabelValues("handled"),
		busy:     runs.WithLabelValues("busy"),
		failed:   runs.WithLabelValues("failed"),
	}
}

// RecordRun counts a run: whether the tasks were due, and if so whether
// another caller was bringing them up to date, or it failed.
func (m *RollForwardMetrics) RecordRun(elapsed time.Duration, due, busy, failed bool) {
	m.duration.Observe(elapsed.Seconds())
	switch {
	case failed:
		m.failed.Inc()
	case busy:
		m.busy.Inc()
	case due:
		m.handled.Inc()
	}
}
