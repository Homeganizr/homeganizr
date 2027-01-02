package appversion

import (
	"os"
	"regexp"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestOlderComparesTheNumbers(t *testing.T) {
	for _, tt := range []struct {
		version, than string
		want          bool
	}{
		{"0.0.9", "0.0.10", true},
		{"0.0.10", "0.0.9", false},
		{"1.2.3", "1.2.3", false},
		{"1.2.2", "1.2.3", true},
		{"1.2.4", "1.2.3", false},
		{"1.1.9", "1.2.3", true},
		{"1.3.0", "1.2.3", false},
		{"0.9.9", "1.2.3", true},
		{"2.0.0", "1.2.3", false},
		{"9.0.0", "10.0.0", true},
		{"999999999.0.0", "1.0.0", false},
		{"0.0.0", "0.0.999999999", true},
	} {
		assert.Equal(t, tt.want, older(tt.version, tt.than), "%s older than %s", tt.version, tt.than)
	}
}

// Each text would be older than 9.9.9 if its numbers were read anyway.
func TestATextThatIsNotAVersionIsNeverOlder(t *testing.T) {
	for _, version := range []string{
		"", " ", "dev", "1", "1.2", "1.2.3.4", "v1.2.3", "1.2.3-rc.1", "1.2.3+4", " 1.2.3", "1.2.3 ", "1.2.3\n",
		"1..3", ".1.2", "1.2.", "-1.2.3", "+1.2.3", "1.2.x", "0x1.2.3", "1,2,3", "1.2.3, 1.2.3", "\u0661.2.3",
		"0.0.1000000000", "0.0.18446744073709551616", "0.0." + strings.Repeat("0", 60000), strings.Repeat("0.", 30000),
	} {
		assert.False(t, older(version, "9.9.9"), "%.40q", version)
	}
}

func TestTheMinimumIsAVersion(t *testing.T) {
	_, ok := parse(Minimum)
	assert.True(t, ok)
	assert.False(t, TooOld(Minimum))
	assert.True(t, TooOld("0.0.0"))
}

func TestEachMinimumHasItsReason(t *testing.T) {
	require.NotEmpty(t, minimums)
	assert.Equal(t, Minimum, minimums[len(minimums)-1].version, "the last row of minimums must be the current Minimum: add a row with its reason and who decided it")
	for i, row := range minimums {
		_, ok := parse(row.version)
		assert.True(t, ok, row.version)
		assert.NotEmpty(t, row.reason, row.version)
		assert.NotEmpty(t, row.decided, row.version)
		if i > 0 {
			assert.True(t, older(minimums[i-1].version, row.version), "%s comes after %s", row.version, minimums[i-1].version)
		}
	}
}

// An app built from this checkout must not be refused by the server built
// from it, and that server must not recommend an app that does not exist yet.
func TestTheVersionsAreInOrder(t *testing.T) {
	app := versionOfTheApp(t)
	_, ok := parse(Recommended)
	require.True(t, ok)
	assert.False(t, TooOld(app), "app/pubspec.yaml has version %s, lower than the minimum %s the server works with: raise it there too", app, Minimum)
	assert.False(t, older(Recommended, Minimum), "the recommended version %s is lower than the minimum %s", Recommended, Minimum)
	assert.False(t, older(app, Recommended), "the recommended version %s is higher than %s, the version in app/pubspec.yaml", Recommended, app)
}

func versionOfTheApp(t *testing.T) string {
	t.Helper()
	pubspec, err := os.ReadFile("../../../app/pubspec.yaml")
	require.NoError(t, err)
	// The build number after "+" is not part of the version.
	found := regexp.MustCompile(`(?m)^version: *([^+\s]+)(?:\+[0-9]+)? *$`).FindSubmatch(pubspec)
	require.NotNil(t, found, "app/pubspec.yaml has no version")
	version := string(found[1])
	_, ok := parse(version)
	require.True(t, ok, "the version %q of app/pubspec.yaml is not three numbers", version)
	return version
}
