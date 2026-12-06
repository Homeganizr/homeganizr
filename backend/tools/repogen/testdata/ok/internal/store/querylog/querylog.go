// Package querylog is the fixture's query-log package. Its QueryLog is the
// real one, so the generated wrappers can be run (see TestQueryLogOutputRuns).
package querylog

import real "github.com/homeganizr/homeganizr/backend/internal/store/querylog"

type QueryLog = real.QueryLog
