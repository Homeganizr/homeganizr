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
SELECT count(*)::int FROM occurrences WHERE household_id = $1 AND state = 'open';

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
SELECT * FROM tasks WHERE household_id = $1 AND id = $2;

-- name: GetTaskForUpdate :one
-- Holds the task's row until the transaction ends: every change to a task or
-- to its occurrences takes it first, so they happen one after the other.
SELECT * FROM tasks WHERE household_id = $1 AND id = $2 FOR UPDATE;

-- name: UpdateTask :one
UPDATE tasks SET title = @title, notes = @notes, schedule_kind = @schedule_kind, one_off_mode = @one_off_mode,
    one_off_date = @one_off_date, after_completion_every = @after_completion_every,
    after_completion_unit = @after_completion_unit, after_completion_first_due = @after_completion_first_due,
    schedule_end = @schedule_end, calendar_pattern = @calendar_pattern, calendar_every = @calendar_every,
    calendar_unit = @calendar_unit, calendar_weekdays = @calendar_weekdays,
    calendar_day_of_month = @calendar_day_of_month, calendar_ordinal = @calendar_ordinal,
    calendar_weekday = @calendar_weekday, calendar_from = @calendar_from, miss_policy = @miss_policy,
    time_of_day = @time_of_day, assignee_id = @assignee_id, room_id = @room_id, updated_at = @at
WHERE household_id = @household_id AND id = @id
RETURNING *;

-- name: OpenOccurrence :one
-- follows_id names the occurrence whose completion or discard set this one
-- (00007); NULL for a task's first occurrence and one an edit opens.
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
SELECT * FROM occurrences WHERE household_id = $1 AND id = $2;

-- name: GetOpenOccurrence :one
SELECT * FROM occurrences WHERE household_id = $1 AND task_id = $2 AND state = 'open';

-- name: GetFollowingOccurrence :one
-- The occurrence that the completion or discard of $2 set, whatever its
-- state now: at most one (occurrences_follows_key).
SELECT * FROM occurrences WHERE household_id = $1 AND follows_id = $2;

-- name: DeleteFollowingOccurrence :execrows
-- Takes back the occurrence an action set, when that action is undone. Only
-- an open one that follows another is ever removed (the same rule as the
-- policy occurrences_delete_only_open_next); 0 rows means it was not.
DELETE FROM occurrences
WHERE household_id = @household_id AND id = @id AND state = 'open' AND follows_id IS NOT NULL;

-- name: GetLatestOccurrence :one
-- The task's most recent occurrence: the one an undo brings back, unless it
-- is the next occurrence the undone action set (then the one before).
-- created_at is stamped by the application's clock (OpenOccurrence's @at),
-- and version 7 ids come from the same clock: the order is right as long as
-- the instances' clocks agree and do not step back.
SELECT * FROM occurrences WHERE household_id = $1 AND task_id = $2
ORDER BY created_at DESC, id DESC
LIMIT 1;

-- name: CloseOccurrence :execrows
-- Only an open occurrence changes state; 0 rows means it was not open.
UPDATE occurrences SET state = @state, acted_on = @acted_on, acted_by = @acted_by, acted_at = @acted_at
WHERE household_id = @household_id AND id = @id AND state = 'open';

-- name: ReopenOccurrence :execrows
-- Only a done or discarded occurrence is brought back; the recorded action
-- is cleared.
UPDATE occurrences SET state = 'open', acted_on = NULL, acted_by = NULL, acted_at = NULL
WHERE household_id = @household_id AND id = @id AND state IN ('done', 'discarded');

-- name: ListOpenOccurrences :many
-- What Now shows: every open occurrence of the household, with its task, its
-- task's member and room when it has them. Not the notes: Now does not show
-- them, and they are the largest column.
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
LEFT JOIN members m ON m.household_id = t.household_id AND m.id = t.assignee_id
LEFT JOIN rooms r ON r.household_id = t.household_id AND r.id = t.room_id
WHERE o.household_id = $1 AND o.state = 'open';
