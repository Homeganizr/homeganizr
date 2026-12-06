// Package repolog is the fixture's query-log package. Its QueryLog is the
// real one, so the generated wrappers can be run (see TestQueryLogOutputRuns).
package repolog

import real "github.com/homeganizr/homeganizr/backend/internal/repolog"

type QueryLog = real.QueryLog
