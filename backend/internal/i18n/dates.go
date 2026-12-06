package i18n

import (
	"time"

	"golang.org/x/text/language"
)

var weekdayIDs = [7]MessageID{
	time.Sunday:    DateWeekdaySunday,
	time.Monday:    DateWeekdayMonday,
	time.Tuesday:   DateWeekdayTuesday,
	time.Wednesday: DateWeekdayWednesday,
	time.Thursday:  DateWeekdayThursday,
	time.Friday:    DateWeekdayFriday,
	time.Saturday:  DateWeekdaySaturday,
}

var weekdayRecurringIDs = [7]MessageID{
	time.Sunday:    DateWeekdayRecurringSunday,
	time.Monday:    DateWeekdayRecurringMonday,
	time.Tuesday:   DateWeekdayRecurringTuesday,
	time.Wednesday: DateWeekdayRecurringWednesday,
	time.Thursday:  DateWeekdayRecurringThursday,
	time.Friday:    DateWeekdayRecurringFriday,
	time.Saturday:  DateWeekdayRecurringSaturday,
}

var weekdayPluralIDs = [7]MessageID{
	time.Sunday:    DateWeekdayPluralSunday,
	time.Monday:    DateWeekdayPluralMonday,
	time.Tuesday:   DateWeekdayPluralTuesday,
	time.Wednesday: DateWeekdayPluralWednesday,
	time.Thursday:  DateWeekdayPluralThursday,
	time.Friday:    DateWeekdayPluralFriday,
	time.Saturday:  DateWeekdayPluralSaturday,
}

var monthIDs = [12]MessageID{
	DateMonthJanuary, DateMonthFebruary, DateMonthMarch, DateMonthApril,
	DateMonthMay, DateMonthJune, DateMonthJuly, DateMonthAugust,
	DateMonthSeptember, DateMonthOctober, DateMonthNovember, DateMonthDecember,
}

var dayOrdinalIDs = [31]MessageID{
	DateDayOrdinal1, DateDayOrdinal2, DateDayOrdinal3, DateDayOrdinal4, DateDayOrdinal5,
	DateDayOrdinal6, DateDayOrdinal7, DateDayOrdinal8, DateDayOrdinal9, DateDayOrdinal10,
	DateDayOrdinal11, DateDayOrdinal12, DateDayOrdinal13, DateDayOrdinal14, DateDayOrdinal15,
	DateDayOrdinal16, DateDayOrdinal17, DateDayOrdinal18, DateDayOrdinal19, DateDayOrdinal20,
	DateDayOrdinal21, DateDayOrdinal22, DateDayOrdinal23, DateDayOrdinal24, DateDayOrdinal25,
	DateDayOrdinal26, DateDayOrdinal27, DateDayOrdinal28, DateDayOrdinal29, DateDayOrdinal30,
	DateDayOrdinal31,
}

// WeekdayName returns the name of a weekday in the language, as written
// inside a sentence ("Monday"; "lundi" in French).
func WeekdayName(tag language.Tag, w time.Weekday) string {
	return Render(tag, weekdayIDs[w], nil)
}

// WeekdayRecurringName returns the name of a weekday that repeats, with the
// article the language puts before it if it needs one: "le lundi" in French
// ("Monday" in English, which does not use it).
func WeekdayRecurringName(tag language.Tag, w time.Weekday) string {
	return Render(tag, weekdayRecurringIDs[w], nil)
}

// WeekdayPluralName returns the name of a weekday in the plural: "lundis" in
// French, "lunes" in Spanish ("Mondays" in English, which does not use it).
func WeekdayPluralName(tag language.Tag, w time.Weekday) string {
	return Render(tag, weekdayPluralIDs[w], nil)
}

// MonthName returns the name of a month in the language, as written inside
// a sentence.
func MonthName(tag language.Tag, m time.Month) string {
	return Render(tag, monthIDs[m-1], nil)
}

// DayOrdinal returns a day of the month, 1 to 31, as the language writes it
// to name that day: "1st", "15th"; "1er", "15" in French.
func DayOrdinal(tag language.Tag, day int) string {
	return Render(tag, dayOrdinalIDs[day-1], nil)
}
