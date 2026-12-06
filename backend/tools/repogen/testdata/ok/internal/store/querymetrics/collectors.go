package querymetrics

import (
	"time"

	"github.com/prometheus/client_golang/prometheus"
)

type collectors struct{}

func collectorsFor(prometheus.Registerer) *collectors { return &collectors{} }

func (*collectors) observe(string, string, time.Time, error) {}
