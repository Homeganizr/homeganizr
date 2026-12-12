-- Tasks and occurrences (00006_tasks.sql). These run only inside the
-- transactor's household transaction. Each one names the household itself
-- (the repository passes the transaction's household, never a value from a
-- service), and row-level security enforces the same rule a second time.

-- name: LockTasks :exec
-- Serialises, until the transaction ends, the changes that can add an open
-- task to the household (creating, editing and bringing back a task) and the
-- removal of a room, so that the ceiling on open tasks is counted and written
-- without another such change in between, and so that every lock is taken in
-- one order. Same pattern as LockRooms, under another key.
SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.tasks:' || $1::text, 0));

-- name: CountOpenOccurrences :one
-- The tasks with something to do: a paused or deleted task never has an
-- open occurrence (00011, the service's rule); the join says so a second
-- time.
SELECT count(*)::int FROM occurrences o
JOIN tasks t ON t.household_id = o.household_id AND t.id = o.task_id
WHERE o.household_id = $1 AND o.state = 'open' AND t.paused_at IS NULL AND t.deleted_at IS NULL;

-- name: CountPausedTasks :one
-- The household's paused tasks, for their ceiling (tasks_paused_idx).
SELECT count(*)::int FROM tasks WHERE household_id = $1 AND paused_at IS NOT NULL AND deleted_at IS NULL;

-- name: CreateTask :one
INSERT INTO tasks (id, household_id, title, notes, schedule_kind, one_off_mode, one_off_date,
    after_completion_every, after_completion_unit, after_completion_first_due, schedule_end,
    calendar_pattern, calendar_every, calendar_unit, calendar_weekdays, calendar_day_of_month,
    calendar_ordinal, calendar_weekday, calendar_from, miss_policy, time_of_day,
    assignee_id, room_id, created_at, updated_at)
VALUES (@id, @household_id, @title, @notes, @schedule_kind, @one_off_mode, @one_off_date,
    @after_completion_every, @after_completion_unit, @after_completion_first_due, @schedule_end,
    @calendar_pattern, @calendar_every, @calendar_unit, @calendar_weekdays, @calendar_day_of_month,
    @calendar_ordinal, @calendar_weekday, @calendar_from, @miss_policy, @time_of_day,
    @assignee_id, @room_id, @at, @at)
RETURNING *;

-- name: GetTask :one
-- A deleted task is never read again (00011): it is not found.
SELECT * FROM tasks WHERE household_id = $1 AND id = $2 AND deleted_at IS NULL;

-- name: GetTaskForUpdate :one
-- Holds the task's row until the transaction ends: every change to a task or
-- to its occurrences takes it first, so they happen one after the other. A
-- deleted task is not found. A change that waited here for the task's
-- deletion finds no row (PostgreSQL checks the WHERE again on the row the
-- deletion committed, which now has deleted_at set, and neither returns nor
-- locks it), so it sees the task as deleted.
SELECT * FROM tasks WHERE household_id = $1 AND id = $2 AND deleted_at IS NULL FOR UPDATE;

-- name: UpdateTask :one
UPDATE tasks SET title = @title, notes = @notes, schedule_kind = @schedule_kind, one_off_mode = @one_off_mode,
    one_off_date = @one_off_date, after_completion_every = @after_completion_every,
    after_completion_unit = @after_completion_unit, after_completion_first_due = @after_completion_first_due,
    schedule_end = @schedule_end, calendar_pattern = @calendar_pattern, calendar_every = @calendar_every,
    calendar_unit = @calendar_unit, calendar_weekdays = @calendar_weekdays,
    calendar_day_of_month = @calendar_day_of_month, calendar_ordinal = @calendar_ordinal,
    calendar_weekday = @calendar_weekday, calendar_from = @calendar_from, miss_policy = @miss_policy,
    time_of_day = @time_of_day, assignee_id = @assignee_id, room_id = @room_id, updated_at = @at
WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL
RETURNING *;

-- name: SetTaskPaused :one
-- Pauses (@paused_at set) or resumes (NULL) a task that is not deleted.
-- Whether it may be is the service's rule; tasks_paused_repeating refuses a
-- one-off task a second time.
UPDATE tasks SET paused_at = sqlc.narg(paused_at)
WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL
RETURNING *;

-- name: DeleteTask :execrows
-- Marks a task deleted, by the member: it and its occurrences are kept, and
-- no query of the app reads it again. 0 rows means it was deleted already
-- (or is not the household's).
UPDATE tasks SET deleted_at = @at, deleted_by = @deleted_by
WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL;

-- name: OpenOccurrence :one
-- follows_id names the occurrence whose completion or discard set this one
-- (00007); NULL for a task's first occurrence and one an edit opens. Like
-- RecordClosedOccurrences, it does not check that the task is not deleted:
-- it runs only for a task created in the same transaction, or whose row the
-- transaction holds through GetTaskForUpdate (which excludes a deleted
-- task, and keeps it from being deleted until the transaction ends).
INSERT INTO occurrences (id, household_id, task_id, state, due, follows_id, created_at)
VALUES (@id, @household_id, @task_id, 'open', @due, @follows_id, @at)
RETURNING *;

-- name: RecordClosedOccurrences :exec
-- Stores occurrences that were never open in storage, directly in the state
-- they ended in: those a task was brought up to date past (missed while
-- nobody looked, 00009). Nobody acted on them, so no member is named; each
-- carries the day its state took effect. One statement for the whole batch,
-- which is at most a year's worth for one task. created_at is the
-- application's clock, like OpenOccurrence's, so the occurrence opened after
-- them in the same transaction is still the task's latest.
-- The four arrays are read side by side, one row per position: ROWS FROM
-- with one unnest each is the multi-argument unnest spelled out (sqlc does
-- not know that form). The repository builds them from one list, so of one
-- length, and caps its length.
INSERT INTO occurrences (id, household_id, task_id, state, due, acted_on, acted_at, created_at)
SELECT m.id, @household_id::uuid, @task_id::uuid, m.state, m.due, m.acted_on, @at::timestamptz, @at::timestamptz
FROM ROWS FROM (unnest(@ids::uuid[]), unnest(@states::text[]), unnest(@dues::date[]), unnest(@acted_ons::date[])) AS m (id, state, due, acted_on);

-- name: GetOccurrence :one
-- The one occurrence query that still reads an occurrence of a deleted task,
-- on purpose: the service (lockOccurrence) reads the occurrence first, to
-- learn its task, then that task's row through GetTaskForUpdate, which
-- excludes a deleted task. Finding the occurrence but not its task is how
-- it tells "its task was deleted" (an undo answers cannot_undo) from "no
-- such occurrence" (occurrence_not_found). Nothing is returned to a caller
-- from an occurrence read here before its task's row has been read that way.
SELECT * FROM occurrences WHERE household_id = $1 AND id = $2;

-- name: GetOpenOccurrence :one
-- Not for a deleted task, as the occurrence queries below: every caller has
-- read the task's row first, with deleted ones excluded, so the condition
-- changes no answer today; it keeps one that does not from reading a
-- deleted task's occurrence.
SELECT * FROM occurrences o WHERE o.household_id = $1 AND o.task_id = $2 AND o.state = 'open'
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.household_id = o.household_id AND t.id = o.task_id AND t.deleted_at IS NULL);

-- name: ListTaskCompletions :many
-- The editor reads this alongside GetTask in the same snapshot. Join the
-- actor through the live-members policy so no former member's id is returned.
SELECT recent.acted_on, m.id AS member_id
FROM (
    SELECT o.household_id, o.acted_on, o.acted_by, o.acted_at, o.id
    FROM occurrences o
    WHERE o.household_id = $1 AND o.task_id = $2 AND o.state = 'done'
    AND EXISTS (SELECT 1 FROM tasks t
        WHERE t.household_id = o.household_id AND t.id = o.task_id AND t.deleted_at IS NULL)
    ORDER BY o.acted_at DESC, o.id DESC
    LIMIT 3
) recent
LEFT JOIN members m ON m.household_id = recent.household_id AND m.id = recent.acted_by
ORDER BY recent.acted_at DESC, recent.id DESC;

-- name: GetFollowingOccurrence :one
-- The occurrence that the completion or discard of $2 set, whatever its
-- state now: at most one (occurrences_follows_key).
SELECT * FROM occurrences o WHERE o.household_id = $1 AND o.follows_id = $2
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.household_id = o.household_id AND t.id = o.task_id AND t.deleted_at IS NULL);

-- name: DeleteFollowingOccurrence :execrows
-- Takes back the occurrence an action set, when that action is undone. Only
-- an open one that follows another is ever removed (the same rule as the
-- policy occurrences_delete_only_open_next); 0 rows means it was not.
DELETE FROM occurrences o
WHERE o.household_id = @household_id AND o.id = @id AND o.state = 'open' AND o.follows_id IS NOT NULL
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.household_id = o.household_id AND t.id = o.task_id AND t.deleted_at IS NULL);

-- name: GetLatestOccurrence :one
-- The task's most recent occurrence: the one an undo brings back, unless it
-- is the next occurrence the undone action set (then the one before).
-- created_at is stamped by the application's clock (OpenOccurrence's @at),
-- and version 7 ids come from the same clock: the order is right as long as
-- the instances' clocks agree and do not step back.
SELECT * FROM occurrences o WHERE o.household_id = $1 AND o.task_id = $2
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.household_id = o.household_id AND t.id = o.task_id AND t.deleted_at IS NULL)
ORDER BY o.created_at DESC, o.id DESC
LIMIT 1;

-- name: CloseOccurrence :execrows
-- Only an open occurrence changes state; 0 rows means it was not open (or
-- its task is deleted).
UPDATE occurrences o SET state = @state, acted_on = @acted_on, acted_by = @acted_by, acted_at = @acted_at
WHERE o.household_id = @household_id AND o.id = @id AND o.state = 'open'
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.household_id = o.household_id AND t.id = o.task_id AND t.deleted_at IS NULL);

-- name: ReopenOccurrence :execrows
-- Only a done or discarded occurrence is brought back; the recorded action
-- is cleared.
UPDATE occurrences o SET state = 'open', acted_on = NULL, acted_by = NULL, acted_at = NULL
WHERE o.household_id = @household_id AND o.id = @id AND o.state IN ('done', 'discarded')
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.household_id = o.household_id AND t.id = o.task_id AND t.deleted_at IS NULL);

-- name: ListOpenOccurrences :many
-- What Now shows: every open occurrence of the household, with its task, its
-- task's member and room when it has them. Not the notes: Now does not show
-- them, and they are the largest column. A paused or deleted task has no
-- open occurrence (00011); the condition says so a second time, so neither
-- can reach Now, Upcoming, the list of tasks or the roll-forward walk.
SELECT o.id AS occurrence_id, o.due,
    t.id AS task_id, t.title, t.schedule_kind, t.one_off_mode, t.one_off_date,
    t.after_completion_every, t.after_completion_unit, t.after_completion_first_due, t.schedule_end,
    t.calendar_pattern, t.calendar_every, t.calendar_unit, t.calendar_weekdays, t.calendar_day_of_month,
    t.calendar_ordinal, t.calendar_weekday, t.calendar_from, t.miss_policy, t.time_of_day,
    t.assignee_id, t.room_id, t.created_at AS task_created_at, t.updated_at AS task_updated_at,
    m.name AS assignee_name, m.colour AS assignee_colour,
    r.name AS room_name
FROM occurrences o
JOIN tasks t ON t.household_id = o.household_id AND t.id = o.task_id
LEFT JOIN members m ON m.household_id = t.household_id AND m.id = t.assignee_id AND m.deleted_at IS NULL
LEFT JOIN rooms r ON r.household_id = t.household_id AND r.id = t.room_id AND r.deleted_at IS NULL
WHERE o.household_id = $1 AND o.state = 'open' AND t.paused_at IS NULL AND t.deleted_at IS NULL;

-- name: ListPausedTasks :many
-- The household's paused tasks that are not deleted, with what a row of the
-- list of tasks shows: the task, its member and room when it has them. Not
-- the notes, as for Now. In no particular order: the service sorts them by
-- title in the member's language.
SELECT t.id AS task_id, t.title, t.schedule_kind, t.one_off_mode, t.one_off_date,
    t.after_completion_every, t.after_completion_unit, t.after_completion_first_due, t.schedule_end,
    t.calendar_pattern, t.calendar_every, t.calendar_unit, t.calendar_weekdays, t.calendar_day_of_month,
    t.calendar_ordinal, t.calendar_weekday, t.calendar_from, t.miss_policy, t.time_of_day,
    t.assignee_id, t.room_id, t.created_at AS task_created_at, t.updated_at AS task_updated_at,
    m.name AS assignee_name, m.colour AS assignee_colour,
    r.name AS room_name
FROM tasks t
LEFT JOIN members m ON m.household_id = t.household_id AND m.id = t.assignee_id AND m.deleted_at IS NULL
LEFT JOIN rooms r ON r.household_id = t.household_id AND r.id = t.room_id AND r.deleted_at IS NULL
WHERE t.household_id = $1 AND t.paused_at IS NOT NULL AND t.deleted_at IS NULL;
