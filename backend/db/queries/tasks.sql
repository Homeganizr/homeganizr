-- Tasks and occurrences. A deleted task is kept, marked, with its occurrences:
-- the queries here leave both out, but where one says otherwise.

-- name: LockTasks :exec
-- Serialises, until the transaction ends, the changes that can add an open
-- task to the household (creating, editing and bringing back a task) and the
-- removal of a place, so that the ceiling on open tasks is counted and written
-- without another such change in between, and so that every lock is taken in
-- one order.
SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.tasks', 0));

-- name: CountOpenOccurrences :one
-- The tasks with something to do: a paused or deleted task never has an
-- open occurrence; the join says so a second time.
SELECT count(*)::int FROM occurrences o
JOIN tasks t ON t.id = o.task_id
WHERE o.state = 'open' AND t.paused_at IS NULL AND t.deleted_at IS NULL;

-- name: CountPausedTasks :one
-- The household's paused tasks, for their ceiling (tasks_paused_idx).
SELECT count(*)::int FROM tasks WHERE paused_at IS NOT NULL AND deleted_at IS NULL;

-- name: CreateTask :one
INSERT INTO tasks (id, title, notes, schedule_kind, one_off_mode, one_off_date,
    after_completion_every, after_completion_unit, after_completion_first_due, schedule_end,
    calendar_pattern, calendar_every, calendar_unit, calendar_weekdays, calendar_day_of_month,
    calendar_ordinal, calendar_weekday, calendar_from, miss_policy, time_of_day,
    assignee_id, created_at, updated_at)
VALUES (@id, @title, @notes, @schedule_kind, @one_off_mode, @one_off_date,
    @after_completion_every, @after_completion_unit, @after_completion_first_due, @schedule_end,
    @calendar_pattern, @calendar_every, @calendar_unit, @calendar_weekdays, @calendar_day_of_month,
    @calendar_ordinal, @calendar_weekday, @calendar_from, @miss_policy, @time_of_day,
    @assignee_id, @at, @at)
RETURNING *;

-- name: GetTask :one
-- A deleted task is never read again: it is not found.
SELECT * FROM tasks WHERE id = $1 AND deleted_at IS NULL;

-- name: GetTaskForUpdate :one
-- Holds the task's row until the transaction ends: every change to a task or
-- to its occurrences takes it first, so they happen one after the other. A
-- deleted task is not found. A change that waited here for the task's
-- deletion finds no row (PostgreSQL checks the WHERE again on the row the
-- deletion committed, which now has deleted_at set, and neither returns nor
-- locks it), so it sees the task as deleted.
SELECT * FROM tasks WHERE id = $1 AND deleted_at IS NULL FOR UPDATE;

-- name: UpdateTask :one
UPDATE tasks SET title = @title, notes = @notes, schedule_kind = @schedule_kind, one_off_mode = @one_off_mode,
    one_off_date = @one_off_date, after_completion_every = @after_completion_every,
    after_completion_unit = @after_completion_unit, after_completion_first_due = @after_completion_first_due,
    schedule_end = @schedule_end, calendar_pattern = @calendar_pattern, calendar_every = @calendar_every,
    calendar_unit = @calendar_unit, calendar_weekdays = @calendar_weekdays,
    calendar_day_of_month = @calendar_day_of_month, calendar_ordinal = @calendar_ordinal,
    calendar_weekday = @calendar_weekday, calendar_from = @calendar_from, miss_policy = @miss_policy,
    time_of_day = @time_of_day, assignee_id = @assignee_id, updated_at = @at
WHERE id = @id AND deleted_at IS NULL
RETURNING *;

-- name: SetTaskPaused :one
-- Pauses (@paused_at set) or resumes (NULL) a task that is not deleted.
-- Whether it may be is the service's rule; tasks_paused_repeating refuses a
-- one-off task a second time.
UPDATE tasks SET paused_at = sqlc.narg(paused_at)
WHERE id = @id AND deleted_at IS NULL
RETURNING *;

-- name: DeleteTask :execrows
-- Marks a task deleted, by the member: it and its occurrences are kept, and
-- no query of the app reads it again. 0 rows means it was deleted already
-- (or does not exist).
UPDATE tasks SET deleted_at = @at, deleted_by = @deleted_by
WHERE id = @id AND deleted_at IS NULL;

-- name: OpenOccurrence :one
-- follows_id names the occurrence whose completion or discard set this one;
-- NULL for a task's first occurrence and one an edit opens. Like
-- RecordClosedOccurrences, it does not check that the task is not deleted:
-- it runs only for a task created in the same transaction, or whose row the
-- transaction holds through GetTaskForUpdate (which excludes a deleted
-- task, and keeps it from being deleted until the transaction ends).
INSERT INTO occurrences (id, task_id, state, due, follows_id, created_at)
VALUES (@id, @task_id, 'open', @due, @follows_id, @at)
RETURNING *;

-- name: RecordClosedOccurrences :exec
-- Stores occurrences that were never open in storage, directly in the state
-- they ended in: those a task was brought up to date past (missed while
-- nobody looked). Nobody acted on them, so no member is named; each
-- carries the day its state took effect. One statement for the whole batch,
-- which is at most a year's worth for one task. created_at is the
-- application's clock, like OpenOccurrence's, so the occurrence opened after
-- them in the same transaction is still the task's latest.
-- The four arrays are read side by side, one row per position: ROWS FROM
-- with one unnest each is the multi-argument unnest spelled out (sqlc does
-- not know that form). The repository builds them from one list, so of one
-- length, and caps its length.
INSERT INTO occurrences (id, task_id, state, due, acted_on, acted_at, created_at)
SELECT m.id, @task_id::uuid, m.state, m.due, m.acted_on, @at::timestamptz, @at::timestamptz
FROM ROWS FROM (unnest(@ids::uuid[]), unnest(@states::text[]), unnest(@dues::date[]), unnest(@acted_ons::date[])) AS m (id, state, due, acted_on);

-- name: GetOccurrence :one
-- The one occurrence query that still reads an occurrence of a deleted task,
-- on purpose: the service (lockOccurrence) reads the occurrence first, to
-- learn its task, then that task's row through GetTaskForUpdate, which
-- excludes a deleted task. Finding the occurrence but not its task is how
-- it tells "its task was deleted" (an undo answers cannot_undo) from "no
-- such occurrence" (occurrence_not_found). Nothing is returned to a caller
-- from an occurrence read here before its task's row has been read that way.
SELECT * FROM occurrences WHERE id = $1;

-- name: GetOpenOccurrence :one
-- Not for a deleted task, as the occurrence queries below: every caller has
-- read the task's row first, with deleted ones excluded, so the condition
-- changes no answer today; it keeps one that does not from reading a
-- deleted task's occurrence.
SELECT * FROM occurrences o WHERE o.task_id = $1 AND o.state = 'open'
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.id = o.task_id AND t.deleted_at IS NULL);

-- name: ListTaskCompletions :many
-- The editor reads this alongside GetTask in the same snapshot. The join
-- leaves out a member who was removed.
SELECT recent.acted_on, m.id AS member_id
FROM (
    SELECT o.acted_on, o.acted_by, o.acted_at, o.id
    FROM occurrences o
    WHERE o.task_id = $1 AND o.state = 'done'
    AND EXISTS (SELECT 1 FROM tasks t
        WHERE t.id = o.task_id AND t.deleted_at IS NULL)
    ORDER BY o.acted_at DESC, o.id DESC
    LIMIT 3
) recent
LEFT JOIN members m ON m.id = recent.acted_by AND m.deleted_at IS NULL
ORDER BY recent.acted_at DESC, recent.id DESC;

-- name: GetFollowingOccurrence :one
-- The occurrence that the completion or discard of $1 set, whatever its
-- state now: at most one (occurrences_follows_key).
SELECT * FROM occurrences o WHERE o.follows_id = $1
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.id = o.task_id AND t.deleted_at IS NULL);

-- name: DeleteFollowingOccurrence :execrows
-- Takes back the occurrence an action set, when that action is undone. Only
-- an open one that follows another is ever removed; 0 rows means it was not.
DELETE FROM occurrences o
WHERE o.id = @id AND o.state = 'open' AND o.follows_id IS NOT NULL
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.id = o.task_id AND t.deleted_at IS NULL);

-- name: GetLatestOccurrence :one
-- The task's most recent occurrence: the one an undo brings back, unless it
-- is the next occurrence the undone action set (then the one before).
-- created_at is stamped by the application's clock (OpenOccurrence's @at),
-- and version 7 ids come from the same clock: the order is right as long as
-- the clock does not step back.
SELECT * FROM occurrences o WHERE o.task_id = $1
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.id = o.task_id AND t.deleted_at IS NULL)
ORDER BY o.created_at DESC, o.id DESC
LIMIT 1;

-- name: CloseOccurrence :execrows
-- Only an open occurrence changes state; 0 rows means it was not open (or
-- its task is deleted).
UPDATE occurrences o SET state = @state, acted_on = @acted_on, acted_by = @acted_by, acted_at = @acted_at
WHERE o.id = @id AND o.state = 'open'
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.id = o.task_id AND t.deleted_at IS NULL);

-- name: ReopenOccurrence :execrows
-- Only a done or discarded occurrence is brought back; the recorded action
-- is cleared.
UPDATE occurrences o SET state = 'open', acted_on = NULL, acted_by = NULL, acted_at = NULL
WHERE o.id = @id AND o.state IN ('done', 'discarded')
AND EXISTS (SELECT 1 FROM tasks t
    WHERE t.id = o.task_id AND t.deleted_at IS NULL);

-- name: ListOpenOccurrences :many
-- What Now shows: every open occurrence of the household, with its task, its
-- task's member when it has one, and its places in their order. Not the notes: Now does not show
-- them, and they are the largest column. A paused or deleted task has no
-- open occurrence; the condition says so a second time, so neither
-- can reach Now, Upcoming, the list of tasks or the roll-forward walk.
SELECT o.id AS occurrence_id, o.due,
    t.id AS task_id, t.title, t.schedule_kind, t.one_off_mode, t.one_off_date,
    t.after_completion_every, t.after_completion_unit, t.after_completion_first_due, t.schedule_end,
    t.calendar_pattern, t.calendar_every, t.calendar_unit, t.calendar_weekdays, t.calendar_day_of_month,
    t.calendar_ordinal, t.calendar_weekday, t.calendar_from, t.miss_policy, t.time_of_day,
    t.assignee_id, t.created_at AS task_created_at, t.updated_at AS task_updated_at,
    m.name AS assignee_name, m.colour AS assignee_colour,
    ARRAY(SELECT l.place_id FROM task_places l
        WHERE l.task_id = t.id AND l.deleted_at IS NULL ORDER BY l.position, l.id)::uuid[] AS place_ids
FROM occurrences o
JOIN tasks t ON t.id = o.task_id
LEFT JOIN members m ON m.id = t.assignee_id AND m.deleted_at IS NULL
WHERE o.state = 'open' AND t.paused_at IS NULL AND t.deleted_at IS NULL;

-- name: ListPausedTasks :many
-- The household's paused tasks that are not deleted, with what a row of the
-- list of tasks shows: the task, its member when it has one, and its places in
-- their order. Not
-- the notes, as for Now. In no particular order: the service sorts them by
-- title in the member's language.
SELECT t.id AS task_id, t.title, t.schedule_kind, t.one_off_mode, t.one_off_date,
    t.after_completion_every, t.after_completion_unit, t.after_completion_first_due, t.schedule_end,
    t.calendar_pattern, t.calendar_every, t.calendar_unit, t.calendar_weekdays, t.calendar_day_of_month,
    t.calendar_ordinal, t.calendar_weekday, t.calendar_from, t.miss_policy, t.time_of_day,
    t.assignee_id, t.created_at AS task_created_at, t.updated_at AS task_updated_at,
    m.name AS assignee_name, m.colour AS assignee_colour,
    ARRAY(SELECT l.place_id FROM task_places l
        WHERE l.task_id = t.id AND l.deleted_at IS NULL ORDER BY l.position, l.id)::uuid[] AS place_ids
FROM tasks t
LEFT JOIN members m ON m.id = t.assignee_id AND m.deleted_at IS NULL
WHERE t.paused_at IS NOT NULL AND t.deleted_at IS NULL;

-- name: HoldPlacesToName :many
-- Those of the places that a task can be at (current ones, Home left out),
-- held until the transaction ends in the order of their ids. A deletion takes
-- the row FOR UPDATE, so KEY SHARE makes it wait; a rename need not.
SELECT id FROM places
WHERE id = ANY (@ids::uuid[]) AND parent_id IS NOT NULL AND deleted_at IS NULL
ORDER BY id FOR KEY SHARE;

-- name: UnlinkTaskPlaces :exec
-- Takes the task away from its places, but for those kept (an empty array,
-- not NULL, keeps none).
UPDATE task_places SET deleted_at = @at::timestamptz, deleted_by = @actor::uuid
WHERE task_id = @task_id AND deleted_at IS NULL AND place_id <> ALL (@kept::uuid[]);

-- name: LinkTaskPlaces :exec
-- Puts the task at the places, each at its position in the list (from 0); a
-- place the task is at already only takes its new position. The two arrays are
-- read side by side, as in RecordClosedOccurrences.
INSERT INTO task_places (id, task_id, place_id, position, created_at)
SELECT l.id, @task_id::uuid, l.place_id, (l.ord - 1)::integer, @at::timestamptz
FROM ROWS FROM (unnest(@ids::uuid[]), unnest(@place_ids::uuid[])) WITH ORDINALITY AS l (id, place_id, ord)
ON CONFLICT (task_id, place_id) WHERE deleted_at IS NULL DO UPDATE SET position = EXCLUDED.position;

-- name: ListPlacesOfTask :many
-- The places a task is at, in their order, each with the room it is in:
-- itself, or the place above it that is directly under Home. Each step up is a
-- lookup of its own (OFFSET 0 keeps it one): joined, PostgreSQL may read all
-- the places per level.
WITH RECURSIVE above AS (
    SELECT l.place_id, l.position, l.id AS link_id, p.name, p.id, p.parent_id
    FROM task_places l
    JOIN places p ON p.id = l.place_id AND p.deleted_at IS NULL
    JOIN tasks t ON t.id = l.task_id AND t.deleted_at IS NULL
    WHERE l.task_id = $1 AND l.deleted_at IS NULL
    UNION
    SELECT a.place_id, a.position, a.link_id, a.name, p.id, p.parent_id
    FROM above a CROSS JOIN LATERAL (
        SELECT q.id, q.parent_id FROM places q
        WHERE q.id = a.parent_id AND q.deleted_at IS NULL
        OFFSET 0
    ) p
)
SELECT a.place_id, a.name, a.id AS room_id
FROM above a JOIN places h ON h.id = a.parent_id
WHERE h.parent_id IS NULL AND h.deleted_at IS NULL
ORDER BY a.position, a.link_id;

-- name: RemoveTaskSteps :exec
-- Takes the task's steps away, but for those kept (an empty array, not NULL,
-- keeps none).
UPDATE task_steps SET deleted_at = @at::timestamptz, deleted_by = @actor::uuid
WHERE task_id = @task_id AND deleted_at IS NULL AND id <> ALL (@kept::uuid[]);

-- name: PutTaskSteps :execrows
-- Gives the task these steps, each at its position in the list (from 0): one
-- that it has takes its new text and position, and keeps its ticks. The two
-- arrays are read side by side, as in RecordClosedOccurrences. The id of a
-- step of another task, or of one taken away, changes nothing.
INSERT INTO task_steps (id, task_id, text, position, created_at)
SELECT s.id, @task_id::uuid, s.text, (s.ord - 1)::integer, @at::timestamptz
FROM ROWS FROM (unnest(@ids::uuid[]), unnest(@texts::text[])) WITH ORDINALITY AS s (id, text, ord)
ON CONFLICT (id) DO UPDATE SET text = EXCLUDED.text, position = EXCLUDED.position
WHERE task_steps.task_id = EXCLUDED.task_id AND task_steps.deleted_at IS NULL;

-- name: ListStepsOfTasks :many
-- The steps of the tasks, each task's in their order, and whether each is
-- ticked for the task's open occurrence: never when none is open. The ticks of
-- an occurrence that ended are not read.
SELECT s.task_id, s.id, s.text, (k.step_id IS NOT NULL)::boolean AS ticked
FROM task_steps s
JOIN tasks t ON t.id = s.task_id AND t.deleted_at IS NULL
LEFT JOIN occurrences o ON o.task_id = s.task_id AND o.state = 'open'
LEFT JOIN step_ticks k ON k.occurrence_id = o.id AND k.step_id = s.id
WHERE s.task_id = ANY (@task_ids::uuid[]) AND s.deleted_at IS NULL
ORDER BY s.task_id, s.position, s.id;

-- name: TickStep :exec
INSERT INTO step_ticks (occurrence_id, step_id, task_id, created_at)
VALUES (@occurrence_id, @step_id, @task_id, @at)
ON CONFLICT (occurrence_id, step_id) DO NOTHING;

-- name: UntickStep :exec
DELETE FROM step_ticks WHERE occurrence_id = @occurrence_id AND step_id = @step_id;

-- name: CopyStepTicks :exec
-- Ticks for one occurrence the current steps that are ticked for another of
-- the same task.
INSERT INTO step_ticks (occurrence_id, step_id, task_id, created_at)
SELECT n.id, k.step_id, k.task_id, k.created_at
FROM step_ticks k
JOIN task_steps s ON s.id = k.step_id AND s.deleted_at IS NULL
JOIN occurrences n ON n.id = @to_id AND n.task_id = k.task_id
WHERE k.occurrence_id = @from_id
ON CONFLICT (occurrence_id, step_id) DO NOTHING;

-- name: HoldItemsToName :many
-- Those of the items that are current, held until the transaction ends in the
-- order of their ids. FOR SHARE and not KEY SHARE: a deletion only updates
-- the item's row, and must wait. One that was deleted while this waited is
-- left out (the WHERE is checked again).
SELECT id FROM items WHERE id = ANY (@ids::uuid[]) AND deleted_at IS NULL ORDER BY id FOR SHARE;

-- name: UnlinkTaskItems :exec
-- Takes the task's items away, but for those kept (an empty array, not NULL,
-- keeps none).
UPDATE task_items SET deleted_at = @at::timestamptz, deleted_by = @actor::uuid
WHERE task_id = @task_id AND deleted_at IS NULL AND item_id <> ALL (@kept::uuid[]);

-- name: LinkTaskItems :exec
-- Names the items the task does not name yet. The two arrays are read side by
-- side, as in RecordClosedOccurrences.
INSERT INTO task_items (id, task_id, item_id, created_at)
SELECT l.id, @task_id::uuid, l.item_id, @at::timestamptz
FROM ROWS FROM (unnest(@ids::uuid[]), unnest(@item_ids::uuid[])) AS l (id, item_id)
ON CONFLICT (task_id, item_id) WHERE deleted_at IS NULL DO NOTHING;

-- name: ListTasksNamingItem :many
-- The tasks naming a current item that are paused or have something to do. A
-- task that has ended is neither.
SELECT t.id
FROM task_items l
JOIN items i ON i.id = l.item_id
JOIN tasks t ON t.id = l.task_id
WHERE l.item_id = $1 AND l.deleted_at IS NULL AND i.deleted_at IS NULL AND t.deleted_at IS NULL
    AND (t.paused_at IS NOT NULL
        OR EXISTS (SELECT 1 FROM occurrences o WHERE o.task_id = t.id AND o.state = 'open'));

-- What follows takes a member who is removed off the tasks and occurrences
-- that name them, and off the links to places and items and the steps they took away, deleted ones
-- included (MemberRepository.Delete).

-- name: LockTasksOfMember :many
SELECT id FROM tasks WHERE assignee_id = @member_id::uuid OR deleted_by = @member_id::uuid ORDER BY id FOR UPDATE;

-- name: ClearTasksAssignee :exec
UPDATE tasks SET assignee_id = NULL WHERE assignee_id = @member_id::uuid;

-- name: ClearTasksDeleter :exec
UPDATE tasks SET deleted_by = NULL WHERE deleted_by = @member_id::uuid;

-- name: ClearTaskPlacesDeleter :exec
UPDATE task_places SET deleted_by = NULL WHERE deleted_by = @member_id::uuid;

-- name: ClearTaskStepsDeleter :exec
UPDATE task_steps SET deleted_by = NULL WHERE deleted_by = @member_id::uuid;

-- name: ClearTaskItemsDeleter :exec
UPDATE task_items SET deleted_by = NULL WHERE deleted_by = @member_id::uuid;

-- name: ClearOccurrencesActor :exec
UPDATE occurrences SET acted_by = NULL WHERE acted_by = @member_id::uuid;
