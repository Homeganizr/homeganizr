package observability

import (
	"slices"
	"testing"
)

// WithOwnFormats adds formats to this module's own error formats for the
// rest of the test, as if a fmt.Errorf or errors.New call outside tests
// wrote them.
func WithOwnFormats(t *testing.T, formats ...string) {
	t.Helper()
	saved := ownFormats
	ownFormats = append(slices.Clone(saved), formats...)
	ownFormatsByWraps = onceFormats()
	t.Cleanup(func() {
		ownFormats = saved
		ownFormatsByWraps = onceFormats()
	})
}
