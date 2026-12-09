package observability

import (
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/prometheus/client_golang/prometheus"
)

// RegisterDBPoolMetrics exports the app pool's statistics on each scrape.
func RegisterDBPoolMetrics(reg prometheus.Registerer, pool *pgxpool.Pool) {
	reg.MustRegister(&dbPoolCollector{
		pool: pool,
		inUse: prometheus.NewDesc("homeganizr_db_pool_connections_in_use",
			"Database connections currently acquired from the pool.", nil, nil),
		idle: prometheus.NewDesc("homeganizr_db_pool_connections_idle",
			"Database connections currently idle in the pool.", nil, nil),
		limit: prometheus.NewDesc("homeganizr_db_pool_connections_limit",
			"Maximum database connections in the pool.", nil, nil),
		waits: prometheus.NewDesc("homeganizr_db_pool_acquire_waits_total",
			"Successful database pool acquisitions that waited for a connection to be released or constructed.", nil, nil),
		waitSeconds: prometheus.NewDesc("homeganizr_db_pool_acquire_wait_seconds_total",
			"Time in seconds spent waiting for successful database pool acquisitions that had to wait for release or construction.", nil, nil),
	})
}

type dbPoolCollector struct {
	pool                                   *pgxpool.Pool
	inUse, idle, limit, waits, waitSeconds *prometheus.Desc
}

func (c *dbPoolCollector) Describe(ch chan<- *prometheus.Desc) {
	ch <- c.inUse
	ch <- c.idle
	ch <- c.limit
	ch <- c.waits
	ch <- c.waitSeconds
}

func (c *dbPoolCollector) Collect(ch chan<- prometheus.Metric) {
	stat := c.pool.Stat()
	ch <- prometheus.MustNewConstMetric(c.inUse, prometheus.GaugeValue, float64(stat.AcquiredConns()))
	ch <- prometheus.MustNewConstMetric(c.idle, prometheus.GaugeValue, float64(stat.IdleConns()))
	ch <- prometheus.MustNewConstMetric(c.limit, prometheus.GaugeValue, float64(stat.MaxConns()))
	ch <- prometheus.MustNewConstMetric(c.waits, prometheus.CounterValue, float64(stat.EmptyAcquireCount()))
	ch <- prometheus.MustNewConstMetric(c.waitSeconds, prometheus.CounterValue, stat.EmptyAcquireWaitTime().Seconds())
}
