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
	households := prometheus.NewCounterVec(prometheus.CounterOpts{
		Name: "homeganizr_roll_forward_households_total",
		Help: "Household visits by roll-forward job outcome.",
	}, []string{"outcome"})
	reg.MustRegister(duration, households)
	return &RollForwardMetrics{
		duration: duration,
		handled:  households.WithLabelValues("handled"),
		busy:     households.WithLabelValues("busy"),
		failed:   households.WithLabelValues("failed"),
	}
}

func (m *RollForwardMetrics) RecordRun(elapsed time.Duration, handled, busy, failed int) {
	m.duration.Observe(elapsed.Seconds())
	m.handled.Add(float64(handled))
	m.busy.Add(float64(busy))
	m.failed.Add(float64(failed))
}
