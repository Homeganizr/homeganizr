---
title: Scheduling and storage
tags:
  - architecture
---

# Scheduling and storage

Status: The scheduling engine, task and occurrence storage, the roll-forward job, and pausing, resuming and deleting tasks are implemented.

Part of [[architecture]]. See [[product#Schedules]] for the scheduling rules and [[frontend#Frontend data]] for how screens use them.

Also built: the Upcoming screen ([[product#Upcoming]]), with `getUpcoming` in [[#Tasks and occurrences]]: the first reader of the scheduling engine's projections outside the editor's preview.

## Tasks and occurrences

The member-facing rules are in [[product#One-off tasks on Now]]; the states of an occurrence are in [[product#Occurrence states]]. All three kinds of task exist: one-off, repeating after completion ([[product#Tasks that repeat after completion]]) and repeating on the calendar ([[product#Tasks that repeat on the calendar, and auto-discard]]).

**Storage.** Two tables of household data, under the rules of [[tenancy#Households and tenancy]]: row-level security enabled and forced, grants per column and per command.

- `tasks` holds the definition: title, notes, schedule, optional member and place (`tasks.place_id`: any current place except Home, see [[places#Tasks and places]]). The schedule is stored in columns named after its kind: `schedule_kind` (`one_off`, `after_completion` or `calendar`) with, for a one-off task, `one_off_mode` and `one_off_date`, and for a task that repeats after completion `after_completion_every` (1 to 999), `after_completion_unit` and `after_completion_first_due`; a check per kind holds that exactly the columns of the kind are set. `schedule_end` is the optional end date of a repeating task, named for the schedule and not for the kind so that the calendar kind can use it; a check refuses one before the first due date. The calendar kind has its own nullable `calendar_*` columns under the same per-kind check; its chosen weekdays are one bitmask column, read back Monday first. `miss_policy` is a NOT NULL column whose default is stays until handled, so tasks from before it keep staying. `time_of_day` is a nullable `time` column holding the task's optional [[product#Time of day|time of day]] in the household's time zone; a check holds it to a whole minute and another refuses one on a one-off task with no date. Its migration's down drops the column without a refusal: a time is an indication, and nothing else is lost with it. Nothing is stored as JSON. `paused_at` marks a paused task (a check holds that only a repeating task has it), and `deleted_at` with `deleted_by` a deleted one ([[#Pausing, resuming and deleting]]); all three are empty for an ordinary task. Their migration refuses to run down while any task is paused or deleted. The migration that added the calendar kind refuses to run down while a calendar task or an auto-discard task exists. The migration that added the after-completion kind refuses to run down while a repeating task exists, since going down would lose it; the `follows_id` links are dropped by the down without a refusal, since they serve only an undo, for seconds.
- `occurrences` keeps every instance that was ever anybody's to do, with its state (open, done, discarded, expired, superseded), its date when it has one, and for a state change the day it took effect in the household's time zone, the member who acted and when. All five are written: expired by [[#Rolling occurrences forward]], recorded on the occurrence's own date and naming no member. The date is a whole day. An occurrence stores no time: the [[product#Time of day|time of day]] belongs to the task (below), so every occurrence of a task has the same one.
- **The next occurrence names the one it follows.** When completing or discarding an occurrence of a repeating task opens the next one, the new row's `follows_id` names the occurrence that was acted on (the reference carries the household and the task, so an occurrence only ever follows one of its own task; a row cannot follow itself, a unique partial index allows one follower per occurrence, and the reference refuses the removal of a row that another one follows, so deleting can never cut a link). This is how an undo finds what the action created. It is the one case where a row is deleted: an undo removes the follower, which nobody ever had to do ([[product#Tasks that repeat after completion]]). The application role's DELETE on `occurrences` is narrowed by a restrictive row-level policy to rows that are open and have `follows_id` set, on top of the household policy. That is all the database holds: that the row deleted is the one the action being undone created, within the undo window, is the service's rule. The database does not protect an occurrence's history against the application role, which can already change a state.
- Every reference names the household together with the row, so the database refuses to pair a task with another household's member or place, or an occurrence with another household's task. The `remove_member` database function empties the matching task assignment in the same transaction as the [[tenancy#Members and invites|removal]]. `remove_place` moves the place's tasks, deleted ones too, to the place one level up, or to no place when that is Home ([[tenancy#Places and items]]). Foreign-key actions still set the reference column to `NULL` when a row is physically deleted. Their column lists require PostgreSQL 15.
- Every date column refuses `infinity` and `-infinity`, `households.roll_forward_at` included, and an expired occurrence names no member and always has a date.
- A partial unique index on (household, task) for open occurrences holds "at most one open occurrence per task", and is also what Now and the ceiling count read. The household is in the key so that another household naming an existing task gets the ordinary "not found", not a constraint error that would say the task exists.

**Operations.** Every operation requires a member. They have generated tools awaiting [[mcp#Member access|member access through MCP]].

| Operation | Address | Notes |
|---|---|---|
| `getNow` | `GET /api/v1/now` | The household's day and three lists, already sorted: `due_today`, `still_open`, `any_time`. Open occurrences only; the answer has no state field. It first brings the household up to date when something is due ([[#Rolling occurrences forward]]), so it can write, and can answer 503 `unavailable`, with a message of its own, when another walk of the same household does not finish within a few seconds: up to 2 for the instance's walk lock and 2 more for the roll-forward lock, about 4 in all, and about 8 in the rare case where the day turns during the first walk and a second one is needed; the request timeout caps it. It is not counted by the write limit; the single walk per household is what bounds its cost. |
| `getUpcoming` | `GET /api/v1/upcoming` | What [[product#Upcoming]] shows: `today`, the window (`from` is tomorrow, `to` is today plus 35 days), `tasks` and `days`. `days` holds only the dates that have something, ascending, each with its `entries` already in [[product#The order of a day\|the order of a day]] (the same comparison as Now). Each task is sent once, in `tasks` (what a Now row carries: title, schedule, time of day, person, `place` with the place's id and name, and `room`, the room that holds that place), and an entry names its task by `task_id`: a daily task appears on 35 dates, and repeating it on each made the answer of a household at its limit of 1000 tasks tens of megabytes, where it is now about 3.5 (a test holds it under 4). The arrays carry their bounds in the contract: 1000 tasks, 35 days, 1000 entries a day. An entry is either the task's open occurrence (`actionable: true`, with its `occurrence_id`, which the existing complete, discard and undo operations take) or a projection (`actionable: false`, no identity): the later dates of a calendar task, computed on each read by the scheduling engine's `Project` up to the task's end date and never stored. `deadline: true` marks a one-off shown on its deadline day. It brings the household up to date first, through the same code as `getNow`, with the same 503. No state field, nothing closed. |
| `createTask` | `POST /api/v1/tasks` | Creates the task and its open occurrence in one transaction. Answers a `SavedTask`: the task plus, when it is not on Now today but will be, `shows_on_now_from`, the first day it will be there, worked out in the save's transaction from the engine's `NowSection`; the editor uses it to say "Saved. It will show on Now on". `updateTask` answers the same. The schedule is a `TaskSchedule`: one-off, after-completion or calendar. `miss_policy` (`autoDiscard` or `staysUntilHandled`, camelCase like the other schedule values of the contract; the database keeps its own spelling) is optional; left out, it is the default of the schedule's kind. A one-off task with no date is always stored as `staysUntilHandled`, whatever is sent, and a database check holds it ([[product#If the day passes]]). `time_of_day` is optional: `HH:MM` on a 24-hour clock, in the household's time zone, whatever the member's [[product#Time format\|time format]]. It is refused with 422 `invalid_time_of_day` when it is not a time, and when the task is a one-off with no date. `getTask` and each entry of `getNow` carry it when the task has one. |
| `getTask` | `GET /api/v1/tasks/{taskId}` | The definition, for the editor, with its `miss_policy`, whether it is `paused`, and its [[#Completion history]]. |
| `updateTask` | `PUT /api/v1/tasks/{taskId}` | Every field is sent; one left out is emptied, `time_of_day` included (that is how a time is removed), with two exceptions. `miss_policy` keeps its stored value when left out (it has no empty value, and an older client must never reset it), even when the kind changes. `place_id` left out keeps the task's place, read again under the lock, and `no_place: true` removes it: an editor or an agent that does not mention the place must not drop it. On a create, no `place_id` means no place. An edit that leaves a one-off task without a date stores `staysUntilHandled`. A `PUT` and not a `PATCH` because the generated Go types cannot tell a missing field from a `null` one, and "nobody" must be sayable. |
| `completeOccurrence`, `discardOccurrence` | `POST /api/v1/occurrences/{occurrenceId}/complete`, `/discard` | Answer 200 with one optional field, `next_date`: the date of the occurrence the action opened, for a repeating task that has not ended. Nothing describes the occurrence that was closed. |
| `undoOccurrence` | `POST /api/v1/occurrences/{occurrenceId}/undo` | Answers 204 with no body. |
| `listTasks` | `GET /api/v1/tasks` | What [[product#All tasks]] shows: `today`, `running` (tasks with an open occurrence, at most 1000) and `paused` (at most 1000). A running task carries what a Now row carries plus `next`, decided by the service: `today`, `on_list_now`, `date`, `deadline` or `any_time`; only `date` and `deadline` carry `next_date`, so nothing says since when a task is on the list. `running` is already in the next-date order of [[product#What it shows]], by the same comparison as Now; `paused` is by title in the member's language, ignoring case and accents, and carries no date, no time of day and nothing about the pause. The browser filters by name and re-sorts A to Z. It brings the household up to date first, through the same code as `getNow`, with the same 503. The household's day, the open occurrences and the paused tasks are read in one read-only snapshot (`DoSnapshot`, a REPEATABLE READ transaction), so a task paused or resumed meanwhile is in exactly one of the two lists; Now and Upcoming read through the same snapshot, and every change still runs at READ COMMITTED. Finished and deleted tasks are never in it. |
| `pauseTask`, `resumeTask` | `POST /api/v1/tasks/{taskId}/pause`, `/resume` | Answer the `SavedTask`, with `paused`. See [[#Pausing, resuming and deleting]]. |
| `deleteTask` | `DELETE /api/v1/tasks/{taskId}` | 204. Reserved for the app: it has no MCP tool ([[product#Deleting]]). |
| `listMembers` | `GET /api/v1/members` | Id, name and colour of each member, oldest first, and `owner`, true for exactly one; for the editor's person choice and the House member list ([[product#The household]]). |
| `updateHousehold` | `PATCH /api/v1/household` | The owner changes the household's time zone ([[product#The household]]); see [[#The owner changes the time zone]]. Answers the household as `getMe` shows it. Reserved for the app: it has no MCP tool. |

- **Today** is today in the household's time zone, from the service's clock. Which list an occurrence is in, and the order inside it, is decided by the service ([[product#Where a task shows on Now]]); the browser never sorts.
- **Time of day.** The time orders and informs, and nothing else ([[product#Time of day]]): which list an occurrence is in, the date checks, the next date and [[#Rolling occurrences forward]] all read the day alone and never the time. Inside a date, entries are ordered by the engine's `schedule.DueMoment(date, time, zone)` (`backend/internal/schedule/moment.go`): the instant of the time on that day, or the start of the next day for a task without one. A time the clocks jump over is due at the instant they jump to; a time that happens twice is due at its first pass. Equal moments are ordered by the time as typed, then by creation, oldest first. It is tested in Paris, Sydney, Lord Howe (a half-hour shift) and Havana, with the host's time zone data and Go's embedded copy. An update that changes only the time is not a schedule change: the open occurrence is kept and nothing is checked again. Nothing is stored, logged or answered about a time having passed.
- **Text.** A title is validated and stored by the same code as [[places#The tree|a place's name]], 1 to 120 characters; the contract accepts up to 600 as sent so that the trimmed length is what counts. Notes are up to 2000 characters (4000 as sent): line endings become LF, runs of spaces are kept, tabs and other control or invisible characters are refused (the joiners only between two visible characters, as in titles), notes of only spaces and line breaks are stored as none, and notes of only invisible characters are refused.
- **Schedule.** The date rule ("today or later") is the scheduling engine's, not rewritten in the service. An update whose schedule equals the stored one is not checked again and leaves the occurrence alone; a different one closes the open occurrence as superseded and opens a new one, in the same transaction, with the one exception the engine knows: changing only the interval or the end date of a task that repeats after completion keeps the open occurrence ([[product#Scheduling details (decided)]]). The engine's `Act` picks the next occurrence after a completion or discard. After-completion tasks advance from the action day. Calendar tasks advance from the acted-on occurrence's scheduled date. The service stores the next occurrence in the same transaction when the rule yields one within the end date.
- **Locks.** Create, edit and undo take the household tasks advisory lock, with a two-second wait before 503 `unavailable`. Edit, complete, discard and undo lock the task row before reading its occurrence again. Each write locks the acting member before committing, and locks referenced places and members when assigning them. Complete and discard skip the advisory lock. [[tenancy#Places and items|Deleting a place]] takes the places lock before the tasks lock. [[tenancy#Members and invites|Member removal]] takes the tasks lock before the affected rows.
- **Open-task ceiling.** Creating a task, editing one in a way that opens a new occurrence when it had none, and undoing an action that produced no follower all check the 1,000-open-task limit. At the limit that undo returns `cannot_undo`. An undo that removes a follower reopens one occurrence for the one it removes. The service reads the clock after it holds the locks.
- **Undo** is accepted while the action is at most `tasks.undo-window` old (default `10s`; the screen offers it for 6) and the applicable occurrence checks still pass. For an action that opened a next occurrence (found by `follows_id`): that next occurrence is still open, and is the task's latest and only open one; it is deleted, then the occurrence acted on is reopened, in one transaction. The next occurrence being open is what is asked, not that nothing ever touched it: an undo still passes after an edit of only the interval, which keeps it, and after it was itself completed and that completion undone. For an action that opened nothing: the occurrence is the task's latest, the task has no other open occurrence, and the household is under the ceiling. "Latest" is decided by the time each occurrence was created, read from the instance's clock: with several instances whose clocks differ, an undo of an occurrence that is no longer the latest could pass if three actions on one task fell inside the difference. Accepted for now. Undo clears the recorded action. If midnight intervened, undo rolls the reopened occurrence forward in the same transaction when the policy requires it.
- **Refusals.** 401 `not_signed_in` for a write by a member removed at that moment; 404 `task_not_found` (also from the schedule preview given a task), `occurrence_not_found` (the same answer for another household's id, and for a next occurrence that an undo took back while a request about it was waiting for the task's row); 409 `occurrence_not_open`, `cannot_undo` (one code whatever the reason, so the answer says nothing about the occurrence's state), `too_many_tasks`; 422 `invalid_title`, `invalid_notes`, `invalid_schedule`, `invalid_time_of_day`, and `member_not_found` or `place_not_found` for an assignee or a place that is not of the household (a place that is unknown, deleted, of another household, or Home; the field is `/place_id`); 429 for writes beyond `tasks.write-rate-per-minute` (default 60) with `tasks.write-burst` (default 20), per member, kept in each instance's memory like the write limit of places and items; 503 `unavailable` on create, edit and undo when the tasks lock cannot be had.
- **Events and logs.** Every committed change publishes `tasks.changed` (see [[live-updates#Real-time events]]). Each state change logs one Info line (`task created`, `task updated`, `occurrence completed`, `occurrence discarded`, `occurrence reopened`) with `task_id` and `occurrence_id` only, plus `next_occurrence_id` on the last three when a next occurrence was opened or taken back.

```mermaid
sequenceDiagram
    participant A as Member
    participant S as Tasks service
    participant DB as PostgreSQL
    participant H as Hub
    A->>S: complete, naming the occurrence
    S->>DB: lock the task's row, read the occurrence again
    alt open and eligible on the current day
        S->>DB: mark done (day, member, time)
        opt repeating task that has not ended
            S->>DB: open the next occurrence, following this one
        end
        S->>DB: commit
        S->>H: publish tasks.changed (a bare signal), audience: the household
        S-->>A: 200, with the next date if there is one
    else closed or already due to roll forward
        S-->>A: 409 occurrence_not_open
    else disappeared while the request waited
        S-->>A: 404 occurrence_not_found
    end
```

## Starting from an earlier completion

The create and preview requests can give `lastDone` in place of `firstDue` for a new after-completion schedule. Both use the scheduling engine to add one interval to that household day and check the resulting first due date, including the end date when given. The saved definition carries the resulting `firstDue`. See [[product#Starting from the last time it was done]].

## Completion history

For the editor's [[product#Done before|Done before panel]], `getTask` reads up to three occurrences in the `done` state, newest action first. Each row uses `acted_on`, the household day on which the member completed it. A row whose acting member has been removed keeps its date and omits the member identity under [[tenancy#Members and invites|household visibility rules]]. Undo reopens the occurrence and clears its recorded action, so the next read drops it from the panel. A last-done date supplied at creation only seeds scheduling.

## Pausing, resuming and deleting

The member-facing rules are in [[product#Pausing]] and [[product#All tasks]]. The decisions belong to the scheduling engine (`Pause`, `Resume`, `Delete` in `backend/internal/schedule`); the service (`backend/internal/service/alltasks.go`) stores what they return.

```mermaid
sequenceDiagram
    participant A as Member
    participant S as Tasks service
    participant DB as PostgreSQL
    participant H as Hub
    A->>S: pause (or delete) a task
    S->>DB: tasks lock, task row, acting member row
    S->>DB: bring that task up to date
    alt a pause, and nothing is open because the task has finished
        S-->>A: 409 task_ended, nothing changed
    else
        S->>DB: close what is open as discarded by the member, today
        S->>DB: set paused_at (or deleted_at and deleted_by), commit
        S->>H: publish tasks.changed
        S-->>A: the saved task (204 for a delete)
    end
    A->>S: resume
    S->>DB: same locks, count the open tasks
    alt the rule gives a date within the end date
        S->>DB: clear paused_at, open the occurrence, commit
        S->>H: publish tasks.changed
        S-->>A: the saved task
    else ended
        S-->>A: 409 task_ended, still paused
    end
```

- **Pause** first brings the task up to date under its row lock, like an edit, then closes what is left open as discarded by the acting member on the household's day, and sets `paused_at`. Nothing records who paused beyond that occurrence. Refusals: 422 `task_not_repeating` for a one-off, 409 `too_many_paused_tasks` at 1000 paused tasks, and 409 `task_ended` when nothing is open once the task is brought up to date, because it has finished: a finished task is not listed, so it is not paused either ([[product#Pausing and resuming]]).
- **Resume** opens the occurrence the engine gives: for a calendar task the first rule date on or after both the resume day and the counted-from date, for a task that repeats after completion the resume day. 409 `task_ended` when the end date has passed or no rule date is left before it, and the task stays paused; 409 `too_many_tasks` at the open-task ceiling. Resuming answers `shows_on_now_from` like a save.
- **Repeating the action changes nothing.** Pausing a paused task and resuming a running one answer 200 with the task as it is; they still count against the write limit.
- **Delete** is a soft delete (owner's decision, 2026-12-08): what is open is closed as for a pause, and the task gets `deleted_at` and `deleted_by`. Every row stays. The queries exclude deleted tasks explicitly (no row-level policy does it): every read and change of a task, the counts, the lists, and the occurrence queries that look for or change an open, following or latest occurrence. So from then on the task answers `task_not_found`, completing or discarding one of its occurrences `occurrence_not_found`, and it is in no list, walk or count. Three task queries read past the mark. `GetOccurrence` lets an undo find the occurrence and then answer `cannot_undo` when the task is gone. The two inserts of occurrences only run for a task created in the same transaction or whose row is held. The database removal functions also access deleted tasks to clear references during [[tenancy#Places and items|room removal]] and [[tenancy#Members and invites|member removal]]. Nothing in the app clears the mark, and nothing removes deleted tasks: how long they are kept is its own issue, "Decide how long deleted tasks are kept".
- **A paused task is left alone.** Now, Upcoming, the roll-forward walk and the open-task count all leave paused tasks out: the reads exclude them, and a paused task has nothing open to walk. An edit of a paused task changes the definition and opens nothing; turning it into a one-off is refused as `invalid_schedule`. The preview given a paused task shows the dates of a resume today.
- **Undo** answers `cannot_undo` once the task is paused or deleted.
- **Locks.** The household's tasks lock, the task row, then the acting member, as an edit. `updated_at` is not touched by any of the three.
- **Events and logs.** Each publishes `tasks.changed` after commit and logs one Info line, `task paused`, `task resumed` or `task deleted`, with `task_id` and `occurrence_id` only.

## Rolling occurrences forward

The member-facing rule is in [[product#When a day ends]] and [[product#Miss policy]]; the decisions belong to the scheduling engine's `RollForward`, never to the service. One code path (`backend/internal/service/rollforward.go`) is reached three ways:

| Trigger | When | What it brings up to date |
|---|---|---|
| The job (`RollForwarder`), the diagram below | In every instance: once at start-up, then every `tasks.roll-forward-interval` (default `1m`) | Every household whose day has turned. Paused and deleted tasks are never part of a walk ([[#Pausing, resuming and deleting]]). |
| `getNow`, `getUpcoming` and `listTasks` (one shared read path; what this section says of `getNow` holds for all three) | Before answering, and only when a first read shows something is due; the same steps as one turn of the diagram's outer loop, without the last one | That household's tasks, so nothing stale is shown even if the job is late |
| Edit | Under the task's row lock | That task. Catch-up writes are part of the edit transaction. |

Complete and discard return 409 `occurrence_not_open` if the occurrence should already have closed. The next read brings it up to date. Undo checks whether its follower is due to roll forward and refuses the undo when it is.

```mermaid
sequenceDiagram
    participant J as RollForwarder
    participant S as Tasks service
    participant DB as PostgreSQL
    participant H as Hub
    J->>S: run
    S->>DB: households_to_roll_forward() (identity transaction)
    loop each household that is due
        Note over S: try the instance's walk lock
        alt Instance lock is busy
            Note over S: skip the household and keep its marker
        else Instance lock acquired
            S->>DB: take a connection and try the advisory lock
            alt Advisory lock is busy
                Note over S,DB: release the connection and walk lock, keep the marker
            else Advisory lock acquired
                S->>DB: read the household and its open occurrences
                loop each due task, in its own transaction
                    S->>DB: lock the task row and reread its occurrence
                    Note over S: compute today's date and call RollForward
                    S->>DB: persist that task's changes
                end
                S->>DB: release the advisory lock and connection
                opt Tasks changed
                    S->>H: publish tasks.changed
                end
                Note over S: release the walk lock
                alt Visit completed
                    S->>DB: set marker to next day's start
                else Visit failed
                    S->>DB: attempt to defer marker by five minutes
                end
            end
        end
    end
    J->>J: record run metrics and log the summary
```

- **Which households.** `households.roll_forward_at` holds the instant of the household's next day start in its time zone; it is finite, the job's write never moves it back, and a write is capped at 4 days ahead of the database's clock. The one write that can move it back is the owner's time-zone change ([[#The owner changes the time zone]]): the cap bounds a wrong value, it does not bring it back nearer. `households_to_roll_forward()` is a `SECURITY DEFINER` function: no argument, at most 1000 due household ids, soonest first (index on `roll_forward_at`, then id), by the database's clock. The function yields no rows with a household set. The repository rejects calls made with the wrong transaction scope. Unlike the sweep functions under [[tenancy#Households and tenancy]], which return a count, it returns ids across households to the application role. That is accepted for now (orchestrator's decision, 2026-12-07): the ids are not secret by themselves, but a separate database role for the job would be tighter, and is its own issue, "Give the roll-forward job its own database role". A new household is due at once. Each household is then handled in its own household transactions, so row-level security is as for any request.
- **Batches.** A run keeps taking batches of 1000 until one comes back short or holds nothing new, up to 100 batches; the next run takes the rest.
- **One walk per household, on one connection.** The job and `getNow` bring a household up to date through the same walk, and callers take turns: inside an instance they queue on a per-household walk lock, waiting at most 2 seconds and holding no connection meanwhile; across instances, the walk takes one connection from the pool and holds a session-level advisory lock on it, the roll-forward lock, asked for without waiting in the database, again and again for at most 2 seconds. Every transaction of the walk runs on that one connection, one after the other, so a walk never waits for a second connection and is never idle inside a transaction; as many walks as the pool has connections cannot block one another. Whoever comes next reads again and finds nothing left to do. A `getNow` that cannot have its turn answers 503 `unavailable` with its own message; the job passes the household over and leaves its `roll_forward_at` alone. When nothing is due, `getNow` takes no lock and writes nothing. Giving the lock back, and rolling back anything uncommitted, get at most 5 seconds; if the lock cannot be confirmed given back, the connection is closed, which frees it. A request timeout shorter than the 2 seconds turns the busy answer into a 504.
- **Lock order.** The instance's walk lock, a pool connection, the household's roll-forward lock, then one task's row at a time, each in its own transaction and let go before the next. Edit and undo take a connection, the tasks advisory lock, the task row and any member or place rows they need. Complete and discard take a connection, the task row and the acting member row. None of those writes acquires a walk or roll-forward lock. One transaction with a savepoint per task was rejected: it would keep every task's row until the end of the walk. The job never changes how many tasks have something to do except by ending one, so the ceiling is not counted.
- **Failures.** A task that cannot be rolled forward is logged at Error and the rest of its household carries on; `getNow` leaves that task out of its answer and never shows it stale. When the walk's connection is lost, the walk stops at the first such error, with one Error line, and `getNow` answers the failure. After a failed visit the job tries to move that household's next attempt five minutes forward. If that write fails, it logs the failure and leaves the marker in place. Households are served soonest first, so while the job is behind, a household put off goes behind everything that was due before its new time, not exactly 5 minutes later.
- **The day** is worked out from the clock and the household's time zone by the engine's `DayStart` and `DateIn` (`backend/internal/schedule/moment.go`, beside `DueMoment`, which uses them), by walking the zone's periods, so the answer does not depend on which instant a library picks when a local midnight is skipped or repeated by a daylight-saving change: the day turns exactly once. The walk over periods always moves forward and is bounded, with a plain search as its fallback, so it ends whatever the time zone data says. The fallback is not dead code: with Go's embedded time zone data it is the usual path, in zones with daylight saving, on the days around each leap-year turn from 2028-12-30 on. It is tested for 18 zones from 1995 to 2100 with both the host's time zone data and Go's embedded copy. A day that a zone skipped entirely starts where the next one starts.
- **How far it scales.** Households are walked one after another, with about 11 database round trips for a household with nothing due and 6 or 7 more with one writing commit for each due task. Every household is visited once a day, whether or not it has tasks. All the households of one time zone turn at the same instant. The background job's [[product#When a day ends|one-minute target]] holds while a time-zone group stays under a few thousand households, estimated from the code at about 5,000 households a minute with one task due each. An open Now screen asks for a fresh list at the change of day, and `getNow` walks its household if the background job has yet to visit it. More instances take the same list in the same order, so the others trail the first and make passes that change nothing. Live task changes reach screens connected to the instance that sent them until events travel between instances ([[live-updates#Shared cache and channel]]). The cloud work is in three issues, "Roll households forward concurrently", "Split roll-forward work between instances" and "Deliver live updates between instances".
- **Long absence.** One step per task. The days missed in between, for which no occurrence was ever stored, are written in one insert, for the last 366 days only ([[product#Scheduling details (decided)]]).
- **Clocks.** The job picks households by the database's clock and decides the day by the instance's. If the instance runs ahead, a household is visited a little late. If it runs behind, by even a few seconds at midnight, the instance still works out yesterday, writes the same `roll_forward_at` back, and finds the same households in its next batch; a run ends when a batch holds nothing new, so those households wait for the next run, one interval later. Either way `getNow` still shows nothing stale.
- **Logs.** Info `tasks rolled forward` with `duration_ms`, `households`, `households_failed` and `tasks` when a household was visited, Debug otherwise and for per-household detail; a household that fails is logged at Error and the others still run. No title is ever logged. These counts are operator logs; nothing derived from them reaches a member or an agent ([[product#Principles]]).
- **Metrics.** The background job records the duration of each run and counts household visits by outcome for operators. See [[observability#Performance metrics]] for the series and the meaning of each outcome.
- **No way to move the clock.** There is no setting for it (owner's decision, 2026-12-07); time-dependent code receives the time, and the tests around midnight and daylight-saving changes pass it in.
- On shutdown the job is stopped first and waited for at most `http.shutdown-timeout`; past that an Error is logged and shutdown goes on. The job's own database work is bounded (its queries end with its context, the release has its 5 seconds); what can still hold shutdown is older than this job: the waits for the mail, live and clean-up goroutines, and a membership transaction that runs without a deadline.

## The owner changes the time zone

The rules a member sees are in [[product#The household]]. `updateHousehold` is owner-only, checked in the service inside the household transaction by the same `requireOwner` that guards members and invites ([[tenancy#Members and invites]]). The checks run in this order: owner, then the zone (422 `invalid_time_zone`, as at household creation), then whether it is the zone the household already has, which succeeds and does nothing. Anyone but the owner therefore gets 403 `not_household_owner` whatever they sent.

```mermaid
sequenceDiagram
    participant O as Owner's browser
    participant S as Household service
    participant DB as PostgreSQL
    participant H as Hub
    O->>S: PATCH /api/v1/household {time_zone}
    S->>DB: one transaction: check owner, write time_zone, set roll_forward_at to the database's now
    DB-->>S: committed
    S->>H: household.changed, whole household
    S->>DB: walk the household (the job's own code path)
    S->>DB: set roll_forward_at to the next day start in the new zone
    S->>H: tasks.changed, whole household
    S-->>O: 200 with the household
```

- **Nothing is converted.** No task, occurrence or end date is rewritten. Dates are whole days and a time of day belongs to the task, so both read the same in any zone.
- **One expiry path.** The change makes the household due at once and then runs the same walk as [[#Rolling occurrences forward]]. If the new zone is on a later day, the days in between end there. If the walk cannot run (another walk holds the household), fails, or leaves some tasks failed, the change stands and the answer is the new zone. `roll_forward_at` stays at the moment the change set it (now, by the database's clock), so the job and `getNow` finish the roll forward. One Warn is logged.
- **Nothing ends twice.** A walk acts only on occurrences dated before today. When the new zone is on the day before, the walk finds nothing, and the day that begins again at the new zone's midnight ends nothing a second time.
- **A write belongs to its zone.** `SetRollForwardAt` (the job's) and `MoveRollForwardAt` (the owner's change) write only while the household still has the zone they were worked out for. A visit that read the old zone and finishes after the change writes nothing, so the household stays due and the next visit works with the new zone, even when the owner changes the zone twice in a row. The failed-visit backoff (`DeferRollForwardAt`) is not tied to a zone and can delay the due mark by at most five minutes.
- **`roll_forward_at` afterwards** is the next day start in the new zone, written exactly (still capped at 4 days), since it can be earlier than the stored value: from Paris to Kolkata in the morning, the next midnight is hours nearer.
- **The database grant.** The application role may update `time_zone` on `households` (migration `00014_household_time_zone`), beside `roll_forward_at` and the agent limits ([[tenancy#Households and tenancy]]).
- **Events and logs.** `household.changed`, then `tasks.changed`, only when the zone really changed ([[live-updates#Real-time events]]). One Info line, `household time zone changed`, with the member and household ids and no zone name.
- **Limits.** The request counts with the member's task writes ([[product#Limits]]).
