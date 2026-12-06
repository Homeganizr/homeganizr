package schedule

import (
	"go/ast"
	"go/parser"
	"go/token"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

// reasonConstants returns every Reason constant declared in invalid.go, by
// name, so a new reason cannot be left out of the checks by forgetting a
// hand-kept list.
func reasonConstants(t *testing.T) map[string]Reason {
	t.Helper()
	f, err := parser.ParseFile(token.NewFileSet(), "invalid.go", nil, 0)
	require.NoError(t, err)
	out := map[string]Reason{}
	for _, d := range f.Decls {
		gd, ok := d.(*ast.GenDecl)
		if !ok || gd.Tok != token.CONST {
			continue
		}
		for _, spec := range gd.Specs {
			vs := spec.(*ast.ValueSpec)
			typ, ok := vs.Type.(*ast.Ident)
			if !ok || typ.Name != "Reason" {
				continue
			}
			for i, name := range vs.Names {
				lit, ok := vs.Values[i].(*ast.BasicLit)
				require.True(t, ok && lit.Kind == token.STRING, "constant %s must be a string literal", name.Name)
				v, err := strconv.Unquote(lit.Value)
				require.NoError(t, err)
				out[name.Name] = Reason(v)
			}
		}
	}
	return out
}

// reasonsWithoutMessage names the reasons of consts that table has no message
// for, and the entries of table that are not a reason.
func reasonsWithoutMessage(consts map[string]Reason, table map[Reason]i18n.MessageID) []string {
	var out []string
	known := map[Reason]bool{}
	for name, r := range consts {
		known[r] = true
		if _, ok := table[r]; !ok {
			out = append(out, "no message for "+name)
		}
	}
	for r := range table {
		if !known[r] {
			out = append(out, "message for "+string(r)+", which is not a declared reason")
		}
	}
	slices.Sort(out)
	return out
}

// The check that every reason has a message sees a reason that lacks one, and
// a message that has no reason.
func TestReasonCheckSeesGaps(t *testing.T) {
	consts := reasonConstants(t)
	require.GreaterOrEqual(t, len(consts), 29, "the reason constants are found")
	assert.Empty(t, reasonsWithoutMessage(consts, reasonMessages))

	short := map[Reason]i18n.MessageID{}
	for r, id := range reasonMessages {
		if r != PausedNew {
			short[r] = id
		}
	}
	assert.Equal(t, []string{"no message for PausedNew"}, reasonsWithoutMessage(consts, short))

	short[Reason("stray")] = i18n.ScheduleInvalidKindUnknown
	assert.Equal(t, []string{"message for stray, which is not a declared reason", "no message for PausedNew"}, reasonsWithoutMessage(consts, short))
}

// Every reason has its own whole-sentence message, and every placeholder of
// it is filled.
func TestEveryReasonHasAMessage(t *testing.T) {
	assert.Empty(t, reasonsWithoutMessage(reasonConstants(t), reasonMessages), "every declared reason has a message in reasonMessages")
	seen := map[i18n.MessageID]Reason{}
	for name, r := range reasonConstants(t) {
		id, ok := reasonMessages[r]
		require.True(t, ok, "reason %s has no message", name)
		if other, dup := seen[id]; dup {
			t.Errorf("reasons %q and %q share the message %q", r, other, id)
		}
		seen[id] = r
		e := &ValidationError{Field: "f", Reason: r, Max: MaxEvery, Start: day("2026-12-05")}
		msg := e.Message(i18n.English)
		assert.NotEqual(t, string(id), msg, "reason %q: message %q is not in the catalogue", r, id)
		assert.NotContains(t, msg, "<no value>", "reason %q", r)
		assert.True(t, strings.HasSuffix(msg, "."), "reason %q: %q is a whole sentence", r, msg)
	}
}

func TestValidationMessages(t *testing.T) {
	err := calWeekdays(1, "2026-12-02").Validate()
	var ve *ValidationError
	require.ErrorAs(t, err, &ve)
	assert.Equal(t, WeekdaysEmpty, ve.Reason)
	assert.Equal(t, "Pick at least one weekday.", ve.Message(i18n.English))
	assert.Equal(t, "invalid schedule: calendar.weekdays: weekdays_empty", err.Error(), "no person's text in the error")

	err = calInterval(0, Weeks, "2026-12-02").Validate()
	require.ErrorAs(t, err, &ve)
	assert.Equal(t, "The number of days, weeks, months or years must be between 1 and 999.", ve.Message(i18n.English))

	err = withEnd(calInterval(1, Weeks, "2026-12-02"), "2026-12-01").Validate()
	require.ErrorAs(t, err, &ve)
	assert.Equal(t, EndBeforeStart, ve.Reason)
	assert.Equal(t, "The end date must not be before Wednesday 2 December 2026.", ve.Message(i18n.English))

	_, err = Create(task(calNth(1, time.Monday, 1, "2026-12-01"), AutoDiscard), day("2026-12-05"))
	require.NoError(t, err)
	_, err = Create(task(oneOff(ScheduledDay, "2026-12-04"), StaysUntilHandled), day("2026-12-05"))
	require.ErrorAs(t, err, &ve)
	assert.Equal(t, OneOffDatePast, ve.Reason)
	assert.Equal(t, "The task's date must be today or later.", ve.Message(i18n.English))

	unknown := &ValidationError{Field: "x", Reason: Reason("no_such_reason")}
	assert.NotEmpty(t, unknown.Message(i18n.English), "an unknown reason still says something")
}
