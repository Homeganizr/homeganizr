package observability

import "github.com/prometheus/client_golang/prometheus"

// PictureErasureMetrics counts what the job that erases picture files did. A
// count of failures that keeps growing means that removed pictures are still
// in the storage.
type PictureErasureMetrics struct {
	erased, failed prometheus.Counter
}

func NewPictureErasureMetrics(reg prometheus.Registerer) *PictureErasureMetrics {
	erasures := prometheus.NewCounterVec(prometheus.CounterOpts{
		Name: "homeganizr_picture_erasures_total",
		Help: "Pictures whose files were to be erased from the storage, by outcome.",
	}, []string{"outcome"})
	reg.MustRegister(erasures)
	return &PictureErasureMetrics{erased: erasures.WithLabelValues("erased"), failed: erasures.WithLabelValues("failed")}
}

func (m *PictureErasureMetrics) RecordRun(erased, failed int) {
	m.erased.Add(float64(erased))
	m.failed.Add(float64(failed))
}
