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
//   - complete or discard: Act with the stored open occurrence and the date
//     the member saw; on ErrStale,
//     roll forward, store, and show the task again;
//   - edit a task: Edit with the stored task, its open occurrence and the
//     edited task;
//   - pause and resume: Pause, Resume;
//   - Now screen: NowSection; Upcoming screen: Project;
//   - editor: Describe, Note; Preview for a new task, PreviewEdit for an
//     edit, Project for a saved task.
//
// Rules decided by docs/product.md, which is their source (this list is only
// a pointer for readers of the code; if it disagrees, the specification
// wins):
//
//   - Dates of state changes (Closed.On), and acting too late: Act refuses
//     (ErrStale) an occurrence the member did not see as the open one, or
//     that rolling forward would close.
//   - Creating: a new task cannot be paused; the date rules of a new task.
//   - Editing: what a schedule change, a policy change and an unchanged
//     schedule do to the open occurrence; a paused task stays paused; a
//     change of only the interval or end date of a repeats-after-completion
//     task keeps its first due date unchecked and its open occurrence.
//   - Pausing and resuming, including a calendar task resumed before its
//     counted-from date.
//   - Dates run from year 1 to 9999.
//
// Choices of the engine itself, where the specification is silent:
//
//   - Long absence: the stored open occurrence is always recorded, however
//     old. The occurrences in between are recorded when their own date is
//     within RecordWindowDays (366) before today.
//   - Month and year steps of a repeats-after-completion task are counted
//     from the previous date and fall back to the last day of a shorter
//     month, so a chain of misses from the 31st can move to the 28th and
//     stay there.
//   - The editor's preview of a repeats-after-completion task assumes each
//     occurrence is done on its due day; the preview of a paused task shows
//     the dates of a resume today.
//   - Two schedules that differ only in the order of their chosen weekdays
//     are the same schedule; a series that would go past 9999 ends.
package schedule
