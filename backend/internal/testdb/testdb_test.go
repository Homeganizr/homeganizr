package testdb

import (
	"context"
	"errors"
	"net/url"
	"os"
	"os/exec"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// The helper's refusals are behaviours of a failing or skipped test, so each
// runs New in a child process of this test binary and reads its outcome.

const childEnv = "HOMEGANIZR_TESTDB_CHILD"

// TestMain turns a run started by child into the child: the one test it runs
// calls New and nothing else, so the suite has no test that only skips.
func TestMain(m *testing.M) {
	if os.Getenv(childEnv) == "1" {
		testing.Main(
			func(_, _ string) (bool, error) { return true, nil },
			[]testing.InternalTest{{Name: "ChildNew", F: func(t *testing.T) { New(t) }}},
			nil, nil)
		return
	}
	os.Exit(m.Run())
}

// child runs New in a child process with the given environment and returns its output
// and whether it exited successfully.
func child(ctx context.Context, t *testing.T, env ...string) (string, bool) {
	t.Helper()
	exe, err := os.Executable()
	require.NoError(t, err)
	cmd := exec.CommandContext(ctx, exe, "-test.v")
	cmd.Env = append(os.Environ(), append([]string{childEnv + "=1", "CI="}, env...)...)
	out, err := cmd.CombinedOutput()
	var exit *exec.ExitError
	if err != nil && !errors.As(err, &exit) {
		require.NoError(t, err)
	}
	return string(out), err == nil
}

func withUser(t *testing.T, rawURL, user, password string) string {
	t.Helper()
	u, err := url.Parse(rawURL)
	require.NoError(t, err)
	u.User = url.UserPassword(user, password)
	return u.String()
}

// Without a server the test is skipped, and in CI it fails.
func TestNewSkipsWithoutAServerButNotInCI(t *testing.T) {
	none := EnvSuperuserURL + "="

	out, ok := child(t.Context(), t, none)
	assert.True(t, ok, out)
	assert.Contains(t, out, "--- SKIP")
	assert.Contains(t, out, "mise run db:up")

	out, ok = child(t.Context(), t, none, "CI=true")
	assert.False(t, ok, "in CI nothing is skipped:\n%s", out)
	assert.NotContains(t, out, "--- SKIP")
}

// Any other reason a database cannot be created is a failure, never a skip.
func TestNewFailsWhenTheDatabaseCannotBeCreated(t *testing.T) {
	url := New(t)
	out, ok := child(t.Context(), t, EnvOwnerURL+"="+withUser(t, url, "hz_testdb_no_such_role", "x"))
	assert.False(t, ok, "the test fails:\n%s", out)
	assert.NotContains(t, out, "--- SKIP")
	assert.Contains(t, out, "create the test database")
}
