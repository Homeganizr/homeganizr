package schedule

import (
	"golang.org/x/text/language"

	"github.com/homeganizr/homeganizr/backend/internal/i18n"
)

// Reason says why a schedule or a task is invalid. The values are stable
// identifiers: programs may compare them, and logs may carry them, since they
// hold nothing a person typed. ValidationError.Message turns one into a whole
// sentence in a person's language.
type Reason string

// Reasons a schedule or task is refused.
const (
	KindMixed            Reason = "kind_mixed"   // more than one kind of rule is set
	KindUnknown          Reason = "kind_unknown" // no known kind
	OneOffModeUnknown    Reason = "one_off_mode_unknown"
	OneOffDateRequired   Reason = "one_off_date_required"
	OneOffDateInvalid    Reason = "one_off_date_invalid"    // not a real date
	OneOffDateUnexpected Reason = "one_off_date_unexpected" // a date on a no-date one-off
	OneOffDatePast       Reason = "one_off_date_past"       // a new one-off dated before today
	UnitUnknown          Reason = "unit_unknown"
	EveryOutOfRange      Reason = "every_out_of_range" // ValidationError.Max is the limit
	FirstDueRequired     Reason = "first_due_required"
	FirstDueInvalid      Reason = "first_due_invalid" // not a real date
	FirstDuePast         Reason = "first_due_past"    // before today
	LastDoneNewTaskOnly  Reason = "last_done_new_task_only"
	LastDoneWithFirstDue Reason = "last_done_with_first_due"
	LastDoneInvalid      Reason = "last_done_invalid"
	LastDoneNotEarlier   Reason = "last_done_not_earlier"
	LastDoneDueInvalid   Reason = "last_done_due_invalid"
	LastDoneDuePast      Reason = "last_done_due_past"
	EndInvalid           Reason = "end_invalid"      // not a real date
	EndBeforeStart       Reason = "end_before_start" // ValidationError.Start is the start
	EndPast              Reason = "end_past"         // an edited end date before today
	NoDateBeforeEnd      Reason = "no_date_before_end"
	PatternUnknown       Reason = "pattern_unknown"
	FromRequired         Reason = "from_required"
	FromInvalid          Reason = "from_invalid"     // not a real date
	FieldUnexpected      Reason = "field_unexpected" // a field the pattern does not use
	WeekdaysEmpty        Reason = "weekdays_empty"
	WeekdayRepeated      Reason = "weekday_repeated"
	WeekdayUnknown       Reason = "weekday_unknown" // not one of the seven days
	WeekdayRequired      Reason = "weekday_required"
	DayOfMonthOutOfRange Reason = "day_of_month_out_of_range"
	OrdinalUnknown       Reason = "ordinal_unknown"
	PolicyUnknown        Reason = "policy_unknown"
	PausedNotRepeating   Reason = "paused_not_repeating"
	PausedNew            Reason = "paused_new"
)

// reasonMessages is the catalogue message of each reason.
var reasonMessages = map[Reason]i18n.MessageID{
	KindMixed:            i18n.ScheduleInvalidKindMixed,
	KindUnknown:          i18n.ScheduleInvalidKindUnknown,
	OneOffModeUnknown:    i18n.ScheduleInvalidOneOffModeUnknown,
	OneOffDateRequired:   i18n.ScheduleInvalidOneOffDateRequired,
	OneOffDateInvalid:    i18n.ScheduleInvalidOneOffDateInvalid,
	OneOffDateUnexpected: i18n.ScheduleInvalidOneOffDateUnexpected,
	OneOffDatePast:       i18n.ScheduleInvalidOneOffDatePast,
	UnitUnknown:          i18n.ScheduleInvalidUnitUnknown,
	EveryOutOfRange:      i18n.ScheduleInvalidEveryRange,
	FirstDueRequired:     i18n.ScheduleInvalidFirstDueRequired,
	FirstDueInvalid:      i18n.ScheduleInvalidFirstDueInvalid,
	FirstDuePast:         i18n.ScheduleInvalidFirstDuePast,
	LastDoneNewTaskOnly:  i18n.ScheduleInvalidLastDoneNewTaskOnly,
	LastDoneWithFirstDue: i18n.ScheduleInvalidLastDoneWithFirstDue,
	LastDoneInvalid:      i18n.ScheduleInvalidLastDoneInvalid,
	LastDoneNotEarlier:   i18n.ScheduleInvalidLastDoneNotEarlier,
	LastDoneDueInvalid:   i18n.ScheduleInvalidLastDoneDueInvalid,
	LastDoneDuePast:      i18n.ScheduleInvalidLastDoneDuePast,
	EndInvalid:           i18n.ScheduleInvalidEndInvalid,
	EndBeforeStart:       i18n.ScheduleInvalidEndBeforeStart,
	EndPast:              i18n.ScheduleInvalidEndPast,
	NoDateBeforeEnd:      i18n.ScheduleInvalidNoDateBeforeEnd,
	PatternUnknown:       i18n.ScheduleInvalidPatternUnknown,
	FromRequired:         i18n.ScheduleInvalidFromRequired,
	FromInvalid:          i18n.ScheduleInvalidFromInvalid,
	FieldUnexpected:      i18n.ScheduleInvalidFieldUnexpected,
	WeekdaysEmpty:        i18n.ScheduleInvalidWeekdaysEmpty,
	WeekdayRepeated:      i18n.ScheduleInvalidWeekdayRepeated,
	WeekdayUnknown:       i18n.ScheduleInvalidWeekdayUnknown,
	WeekdayRequired:      i18n.ScheduleInvalidWeekdayRequired,
	DayOfMonthOutOfRange: i18n.ScheduleInvalidDayOfMonthRange,
	OrdinalUnknown:       i18n.ScheduleInvalidOrdinalUnknown,
	PolicyUnknown:        i18n.ScheduleInvalidPolicyUnknown,
	PausedNotRepeating:   i18n.ScheduleInvalidPausedNotRepeating,
	PausedNew:            i18n.ScheduleInvalidPausedNew,
}

// Message says what is wrong as one sentence in the language, for the person
// filling in the schedule ("Pick at least one weekday."). It names no field
// path and repeats nothing they typed except, for EndBeforeStart, the start
// date as a long date.
func (e *ValidationError) Message(lang language.Tag) string {
	id, ok := reasonMessages[e.Reason]
	if !ok {
		// Every reason has a message (a test checks it); an unknown one
		// still says the schedule is the problem.
		id = i18n.ScheduleInvalidKindUnknown
	}
	return i18n.Compose(lang, func(c *i18n.Composer) string {
		data := i18n.Data{}
		// Switched on the message, not the reason, so that the placeholder
		// check can tell which data goes with which message.
		switch id {
		case i18n.ScheduleInvalidEveryRange:
			data["Max"] = e.Max
		case i18n.ScheduleInvalidEndBeforeStart:
			data["Date"] = longDate(c, e.Start)
		}
		return c.Render(id, data)
	})
}
