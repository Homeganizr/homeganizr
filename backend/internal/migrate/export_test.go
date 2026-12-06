package migrate

import "testing"

// VerboseGoose makes goose write its own lines for the rest of the test, so
// that a test can see where they go.
func VerboseGoose(t *testing.T) {
	t.Helper()
	gooseVerbose = true
	t.Cleanup(func() { gooseVerbose = false })
}
