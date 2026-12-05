// Package schedule is the scheduling engine: pure functions with no I/O, no
// clock reads and no global state. Every day, including "today", is a
// parameter of type Date, a civil calendar day without time zone.
//
// The behaviour is specified in docs/product.md (Schedules, Completing and
// discarding, Pausing, Miss policy and its decided cases, Occurrence
// states). This package implements that specification; it does not decide
// product rules of its own beyond the ones listed at the end.
//
// Model: a task has at most one open occurrence, the only one stored. Later
// calendar dates are projections (Project), never stored. Every step
// returns a Result: the state changes to record, in order (Closed, with
// Existing telling an update of the stored open occurrence from an insert),
// and the open occurrence afterwards.
//
// Service flows:
//
//   - create a task: Create; store the open occurrence;
//   - before reading a task: RollForward with today; store the result;
//   - complete or discard: Act with the stored open occurrence; on ErrStale,
//     roll forward, store, and show the task again;
//   - edit a task: Edit with the stored task, its open occurrence and the
//     edited task;
//   - pause and resume: Pause, Resume;
//   - Now screen: NowSection; Upcoming screen: Project;
//   - editor: Describe, Note; Preview for a new task or a schedule change,
//     Project for a saved task.
//
// Rules that are the engine's own, where the specification is silent:
//
//   - Dates of state changes (Closed.On): Done and Discarded on the action
//     day; Expired on the occurrence's own date (it expired at the end of
//     that day); Superseded on the date of the occurrence that replaced it,
//     or on the day of the schedule edit that closed it.
//   - Long absence: the stored open occurrence is always recorded, however
//     old. The occurrences in between are recorded when their own date is
//     within RecordWindowDays (366) before today.
//   - Month and year steps of a repeats-after-completion task are counted
//     from the previous date and fall back to the last day of a shorter
//     month, so a chain of misses from the 31st can move to the 28th and
//     stay there.
//   - Creating: a new task cannot be paused, and a calendar rule that gives
//     no date between today and its end date is refused.
//   - Acting on an occurrence that rolling forward would close is refused
//     (ErrStale) instead of being recorded as done or discarded.
//   - Editing: the stored occurrence is first brought up to date under the
//     old task. A schedule change starts the new schedule even when nothing
//     was open (a finished one-off, a series past its end date). A paused
//     task whose schedule is edited stays paused, and its new schedule is
//     checked like a new one. Two schedules that differ only in the order
//     of their chosen weekdays are the same schedule.
//   - Pausing first brings the occurrence up to date, so an occurrence that
//     had already expired is recorded as expired, not discarded.
//   - Resuming a calendar task before its counted-from date gives the first
//     rule date on or after the counted-from date.
//   - The editor's preview of a repeats-after-completion task assumes each
//     occurrence is done on its due day.
//   - Dates run from year 1 to 9999; a series that would go past 9999 ends.
package schedule
