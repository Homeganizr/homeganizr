package observability_test

import (
	"runtime"
	"strconv"
	"testing"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/observability"
)

func TestTheAppRegistryExportsGoAndProcessMetrics(t *testing.T) {
	reg := observability.NewMetrics().Registerer().(prometheus.Gatherer)
	scrape := func() uint64 {
		families, err := reg.Gather()
		require.NoError(t, err)
		var gcCount uint64
		required := map[string]bool{
			"go_info": true, "go_goroutines": true, "go_gc_duration_seconds": true,
			"go_memstats_heap_alloc_bytes": true, "go_memstats_sys_bytes": true,
		}
		// The standard process collector depends on platform support and
		// access to process data. Linux containers expose these via procfs.
		if runtime.GOOS == "linux" {
			required["process_cpu_seconds_total"] = true
			required["process_open_fds"] = true
			required["process_max_fds"] = true
		}
		for _, family := range families {
			name := family.GetName()
			delete(required, name)
			switch name {
			case "go_info":
				require.Len(t, family.Metric, 1)
				require.Len(t, family.Metric[0].Label, 1)
				label := family.Metric[0].Label[0]
				assert.Equal(t, "version", label.GetName())
				assert.Equal(t, runtime.Version(), label.GetValue())
			case "go_gc_duration_seconds":
				require.Len(t, family.Metric, 1)
				metric := family.Metric[0]
				require.Empty(t, metric.Label)
				require.NotNil(t, metric.Summary)
				gcCount = metric.Summary.GetSampleCount()
				var quantiles []string
				for _, q := range metric.Summary.Quantile {
					quantiles = append(quantiles, strconv.FormatFloat(q.GetQuantile(), 'f', -1, 64))
				}
				assert.ElementsMatch(t, []string{"0", "0.25", "0.5", "0.75", "1"}, quantiles)
			case "go_goroutines", "go_memstats_heap_alloc_bytes", "go_memstats_sys_bytes", "process_open_fds", "process_max_fds":
				require.Len(t, family.Metric, 1)
				require.Empty(t, family.Metric[0].Label)
				assert.Positive(t, family.Metric[0].Gauge.GetValue())
			case "process_cpu_seconds_total":
				require.Len(t, family.Metric, 1)
				require.Empty(t, family.Metric[0].Label)
				require.NotNil(t, family.Metric[0].Counter)
				assert.GreaterOrEqual(t, family.Metric[0].Counter.GetValue(), float64(0))
			}
		}
		require.Empty(t, required)
		return gcCount
	}
	before := scrape()
	runtime.GC()
	assert.Greater(t, scrape(), before)
}
