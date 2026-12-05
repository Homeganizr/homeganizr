package schedule

import (
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

var allReasons = []Reason{
	KindMixed, KindUnknown, OneOffModeUnknown, OneOffDateRequired, OneOffDateInvalid,
	OneOffDateUnexpected, OneOffDatePast, UnitUnknown, EveryOutOfRange, FirstDueRequired,
	FirstDueInvalid, FirstDuePast, EndInvalid, EndBeforeStart, EndPast, NoDateBeforeEnd,
	PatternUnknown, FromRequired, FromInvalid, FieldUnexpected, WeekdaysEmpty, WeekdayRepeated,
	WeekdayUnknown, WeekdayRequired, DayOfMonthOutOfRange, OrdinalUnknown, PolicyUnknown,
	PausedNotRepeating, PausedNew,
}

// Every reason has its own whole-sentence message, and every placeholder of
// it is filled.
func TestEveryReasonHasAMessage(t *testing.T) {
	require.Len(t, reasonMessages, len(allReasons), "reasonMessages and allReasons list the same reasons")
	seen := map[i18n.MessageID]Reason{}
	for _, r := range allReasons {
		id, ok := reasonMessages[r]
		require.True(t, ok, "reason %q has no message", r)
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
