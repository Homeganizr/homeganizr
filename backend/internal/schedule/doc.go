// Package schedule is the scheduling engine: pure functions with no I/O, no
// clock reads and no global state. Every day, including "today", is a
// parameter of type Date, a civil calendar day without time zone.
//
// Model: a task has at most one open occurrence. An active repeating task
// always has exactly one, which may be dated in the future (it is the
// "nearest occurrence" that can be completed early). Later calendar dates
// are projections (Project), never stored.
//
// Typical service flow:
//
//   - create a task: First, then RollForward, store the result;
//   - before reading or acting on a task: RollForward with today, store the
//     returned Closed entries and the new open occurrence;
//   - complete or discard: Act;
//   - pause and resume: Pause, Resume;
//   - Now screen: NowSection; Upcoming screen: Project;
//   - editor: Describe, Note, Preview (unsaved) or Project (saved).
//
// Rules decided here where the product specification is silent:
//
//   - A calendar task's first occurrence is the first rule date on or after
//     both its counted-from date and the day it is created.
//   - An after-completion task's first occurrence is its first due date as
//     entered, even when that is in the past.
//   - End dates are inclusive. Validation rejects an end date before the
//     counted-from date or first due date.
//   - "Every N weeks" with chosen weekdays counts weeks Monday to Sunday; the
//     week containing the counted-from date is week 0.
//   - Month cycles (day of month, Nth weekday, every N months or years) are
//     counted from the month of the counted-from date. A rule date earlier
//     in that month than the counted-from date does not count.
//   - Every N months on the 31st, and 29 February yearly, are always computed
//     from the anchor, falling back to the last day of a shorter month; they
//     never drift.
//   - Nth weekday: 1 to 5 or last. A month without a fifth such weekday is
//     skipped (the rule does not fall back to the fourth or the last).
//   - After completion with auto-discard: each missed occurrence is followed
//     by one due one interval after the missed date, so a chain of misses is
//     computed step by step (month steps from the 31st can shorten to the
//     28th and stay there, as the rule is relative to the previous date).
//   - Long gaps: see RollForward and RecordWindowDays.
//   - Pausing closes the open occurrence as Discarded, on the pause day.
//   - Resuming an after-completion task makes it due on the resume day, even
//     if its first due date had not yet arrived; resuming after the end date
//     gives no occurrence.
package schedule
