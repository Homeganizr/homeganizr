-- +goose Up
-- Tasks that repeat after completion: every N days, weeks, months or years
-- after the day the previous occurrence was completed or discarded, first due
-- on a given day, until an optional end date (inclusive). Added the way
-- 00006_tasks.sql says a later kind is added: nullable columns of its own
-- (ALTER TABLE ... ADD COLUMN rewrites nothing), a widened kind check and a
-- shape check for the new columns. Nothing is stored as JSON. No miss policy
-- yet: every task stays until handled.

-- The rule. Set exactly when the kind is after_completion.
ALTER TABLE public.tasks
    -- The N of "every N": 1 to 999.
    ADD COLUMN after_completion_every     integer CHECK (after_completion_every BETWEEN 1 AND 999),
    ADD COLUMN after_completion_unit      text CHECK (after_completion_unit IN ('days', 'weeks', 'months', 'years')),
    -- The day the very first occurrence is due. A real day, never infinity.
    ADD COLUMN after_completion_first_due date CHECK (isfinite(after_completion_first_due)),
    -- The last day an occurrence may fall on, inclusive; NULL when the task
    -- never ends. Named for the schedule, not the kind: a calendar kind,
    -- later, has an end date too and widens tasks_schedule_end_shape to use
    -- this column. A real day, never infinity.
    ADD COLUMN schedule_end               date CHECK (isfinite(schedule_end));

ALTER TABLE public.tasks DROP CONSTRAINT tasks_schedule_kind_check;
ALTER TABLE public.tasks ADD CONSTRAINT tasks_schedule_kind_check CHECK (schedule_kind IN ('one_off', 'after_completion'));

-- The three columns of the rule are set together, and exactly for this kind
-- (tasks_one_off_shape already keeps a one-off task's columns to one-off
-- tasks).
ALTER TABLE public.tasks ADD CONSTRAINT tasks_after_completion_shape CHECK (
    (schedule_kind = 'after_completion') = (after_completion_every IS NOT NULL)
    AND (after_completion_every IS NOT NULL) = (after_completion_unit IS NOT NULL)
    AND (after_completion_every IS NOT NULL) = (after_completion_first_due IS NOT NULL)
);

-- An end date belongs to a repeating task, and is never before its first due
-- date.
ALTER TABLE public.tasks ADD CONSTRAINT tasks_schedule_end_shape CHECK (
    schedule_end IS NULL
    OR (schedule_kind = 'after_completion' AND schedule_end >= after_completion_first_due)
);

-- Which occurrence a completion or a discard set. When a member completes or
-- discards an occurrence of a repeating task, the next one is opened in the
-- same transaction, and follows_id names the occurrence that was closed. An
-- undo of that action finds the next one by it (at most one, by the unique
-- index below), checks it is still open and untouched, and deletes it before
-- reopening the closed one. NULL for an occurrence that no action set: the
-- first one of a task, and one opened by an edit of the schedule.
--
-- The reference names the household and the task with the row, like every
-- reference here, so an occurrence can only follow an occurrence of its own
-- task. Deleting an occurrence that another one follows is refused (NO
-- ACTION): the link is never erased. Occurrences are removed with their task
-- or household, which removes the whole chain in one statement (checked at
-- its end, so the refusal does not get in the way), or as an undone next
-- one, which nothing follows (it was still open).
--
-- What the database enforces, and no more: only an open occurrence that
-- follows another can be deleted (the policy below), and never one that
-- another follows. The application role may also change an occurrence's
-- state, so the database does not protect the kept history against that
-- role. That only the follow-up of the action being undone is deleted, within
-- the undo window, is the service's rule.
ALTER TABLE public.occurrences ADD COLUMN follows_id uuid;
ALTER TABLE public.occurrences ADD CONSTRAINT occurrences_household_task_occurrence_key UNIQUE (household_id, task_id, id);
ALTER TABLE public.occurrences ADD CONSTRAINT occurrences_follows_fkey FOREIGN KEY (household_id, task_id, follows_id)
    REFERENCES public.occurrences (household_id, task_id, id) ON DELETE NO ACTION;
ALTER TABLE public.occurrences ADD CONSTRAINT occurrences_follows_other CHECK (follows_id IS NULL OR follows_id <> id);

-- An action sets at most one next occurrence, and an undo finds it by this
-- index, household first. It also serves the foreign key above.
CREATE UNIQUE INDEX occurrences_follows_key ON public.occurrences (household_id, follows_id) WHERE follows_id IS NOT NULL;

-- An undo reads the task's latest occurrence (newest created_at, then id).
-- The index of the task's occurrences, which the foreign key to tasks uses,
-- now also holds that order, so the lookup reads one row however long the
-- task has repeated. It still leads with the same two columns.
DROP INDEX public.occurrences_task_idx;
CREATE INDEX occurrences_task_idx ON public.occurrences (household_id, task_id, created_at DESC, id DESC);

-- Undoing takes the next occurrence back by deleting it: it was never
-- anybody's to do, so nothing of it is kept. DELETE cannot be granted per
-- column, so the application role's right to delete is narrowed by this
-- restrictive policy, which applies on top of occurrences_tenant: the role can
-- delete only an open occurrence that an action set (follows_id set), of its
-- own household. That is all the database enforces; which of those rows the
-- app deletes, and when, is the service's rule (see above).
CREATE POLICY occurrences_delete_only_open_next ON public.occurrences AS RESTRICTIVE FOR DELETE
    USING (state = 'open' AND follows_id IS NOT NULL);

-- The application role (see 00002) is granted exactly what the app does.
-- While the block runs only pg_catalog is searched, and every object is
-- named with its schema.
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NULL OR app = '' OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        RAISE EXCEPTION 'the application role does not exist: create it before migrating'
            USING ERRCODE = 'undefined_object';
    END IF;
    IF app = CURRENT_USER THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    -- A task's new columns are written on creation (INSERT, granted on the
    -- whole table in 00006) and on edit.
    EXECUTE pg_catalog.format('GRANT UPDATE (after_completion_every, after_completion_unit, after_completion_first_due, schedule_end) ON public.tasks TO %I', app);
    -- follows_id is written on insert only (INSERT, granted on the whole
    -- table in 00006) and never updated. An undone next occurrence is
    -- deleted, within occurrences_delete_only_open_next.
    EXECUTE pg_catalog.format('GRANT DELETE ON public.occurrences TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- Takes back the rights, the policy, the index, the columns and the checks
-- above.
--
-- It refuses while a task that repeats after completion exists, rather than
-- lose it: remove those tasks first. The kind check is narrowed first, and its
-- failure is turned into an error that says so. (The check sees every row
-- whatever the row-level security; a SELECT by the migration role might not.)
--
-- It does not refuse for follows_id alone. A task once repeating and edited
-- into a one-off task keeps occurrences that name the one they followed, and
-- those links are dropped with the column. Nothing lasting is lost: a link
-- only serves the undo of the action that set it, which is allowed for
-- seconds; every occurrence, its state and who acted on it, is kept.
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    BEGIN
        ALTER TABLE public.tasks DROP CONSTRAINT tasks_schedule_kind_check;
        ALTER TABLE public.tasks ADD CONSTRAINT tasks_schedule_kind_check CHECK (schedule_kind IN ('one_off'));
    EXCEPTION WHEN check_violation THEN
        -- The constraint and the table are named too: the app's log shows
        -- those, never a database message.
        RAISE EXCEPTION 'tasks that repeat after completion exist: remove them before migrating down'
            USING ERRCODE = 'check_violation', CONSTRAINT = 'tasks_schedule_kind_check', TABLE = 'tasks';
    END;
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE DELETE ON public.occurrences FROM %I', app);
        EXECUTE pg_catalog.format('REVOKE UPDATE (after_completion_every, after_completion_unit, after_completion_first_due, schedule_end) ON public.tasks FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

DROP POLICY occurrences_delete_only_open_next ON public.occurrences;
DROP INDEX public.occurrences_task_idx;
CREATE INDEX occurrences_task_idx ON public.occurrences (household_id, task_id);
DROP INDEX public.occurrences_follows_key;
ALTER TABLE public.occurrences DROP CONSTRAINT occurrences_follows_other;
ALTER TABLE public.occurrences DROP CONSTRAINT occurrences_follows_fkey;
ALTER TABLE public.occurrences DROP CONSTRAINT occurrences_household_task_occurrence_key;
ALTER TABLE public.occurrences DROP COLUMN follows_id;

ALTER TABLE public.tasks DROP CONSTRAINT tasks_schedule_end_shape;
ALTER TABLE public.tasks DROP CONSTRAINT tasks_after_completion_shape;
ALTER TABLE public.tasks
    DROP COLUMN schedule_end,
    DROP COLUMN after_completion_first_due,
    DROP COLUMN after_completion_unit,
    DROP COLUMN after_completion_every;
