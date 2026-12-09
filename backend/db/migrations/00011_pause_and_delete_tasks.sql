-- +goose Up
-- Pausing and deleting a task.
--
-- A paused task is a repeating task that has nothing open and is never
-- brought up to date until it is resumed. paused_at says it is paused, and
-- since when; NULL when it runs. Who paused it is not kept here: pausing
-- closes the task's open occurrence as discarded by that member, which
-- already records it, and nothing shows it.
--
-- A deleted task is kept, with its occurrences, and the app never reads it
-- again (the owner's decision): the queries exclude deleted tasks
-- explicitly, except the few that read past the mark on purpose, listed in
-- docs/scheduling.md under "Pausing, resuming and deleting". deleted_by is the member who deleted it; NULL
-- when that member was removed since (the reference is emptied, as for an
-- assignee). Deleting closes the open occurrence as discarded by that
-- member, as pausing does.
--
-- That a paused or deleted task has no open occurrence is the service's
-- rule, in the same transaction as the change; the database cannot hold a
-- rule across the two tables with a check.
ALTER TABLE public.tasks
    ADD COLUMN paused_at  timestamptz CONSTRAINT tasks_paused_at_finite CHECK (isfinite(paused_at)),
    ADD COLUMN deleted_at timestamptz CONSTRAINT tasks_deleted_at_finite CHECK (isfinite(deleted_at)),
    ADD COLUMN deleted_by uuid;

-- Only a repeating task can be paused. No task is paused yet, so the check
-- holds for every existing row.
ALTER TABLE public.tasks ADD CONSTRAINT tasks_paused_repeating
    CHECK (paused_at IS NULL OR schedule_kind <> 'one_off');

-- Who deleted it belongs to a deleted task only.
ALTER TABLE public.tasks ADD CONSTRAINT tasks_deleted_by_shape
    CHECK (deleted_at IS NOT NULL OR deleted_by IS NULL);

-- The member names the household with the row, as every reference here.
-- Removing the member empties only this column (PostgreSQL 15's column
-- list). The member's removal holds the rows it empties first (the query
-- LockTasksOfMember), in the order every change to tasks takes its locks.
ALTER TABLE public.tasks ADD CONSTRAINT tasks_deleted_by_fkey FOREIGN KEY (household_id, deleted_by)
    REFERENCES public.members (household_id, id) ON DELETE SET NULL (deleted_by);

-- For the action above and the removal's lock: a member's removal finds the
-- tasks they deleted without reading every task of the deployment.
CREATE INDEX tasks_deleted_by_idx ON public.tasks (household_id, deleted_by) WHERE deleted_by IS NOT NULL;

-- What the list of tasks and the ceiling on paused tasks read: the
-- household's paused tasks that are not deleted.
CREATE INDEX tasks_paused_idx ON public.tasks (household_id) WHERE paused_at IS NOT NULL AND deleted_at IS NULL;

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
    -- Pausing and resuming write paused_at; deleting writes deleted_at and
    -- deleted_by. A task is still never removed (no DELETE).
    EXECUTE pg_catalog.format('GRANT UPDATE (paused_at, deleted_at, deleted_by) ON public.tasks TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- Takes back the right, the indexes, the reference, the checks and the
-- columns above.
--
-- It refuses while a task is paused or deleted, rather than lose that: below
-- this migration a paused task would look finished, and a deleted task would
-- come back on every list. Resume the paused tasks first; a deleted task
-- cannot be brought back by the app, so an operator who must go down
-- removes deleted tasks (with their occurrences) by hand first. Each refusal
-- comes from a check (which sees every row whatever the row-level security;
-- a SELECT by the migration role might not), turned into an error that says
-- so.
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    BEGIN
        -- Dropped with its column below.
        ALTER TABLE public.tasks ADD CONSTRAINT tasks_paused_down_check CHECK (paused_at IS NULL OR deleted_at IS NOT NULL);
    EXCEPTION WHEN check_violation THEN
        -- The constraint and the table are named too: the app's log shows
        -- those, never a database message.
        RAISE EXCEPTION 'paused tasks exist: resume them before migrating down'
            USING ERRCODE = 'check_violation', CONSTRAINT = 'tasks_paused_down_check', TABLE = 'tasks';
    END;
    BEGIN
        ALTER TABLE public.tasks ADD CONSTRAINT tasks_deleted_down_check CHECK (deleted_at IS NULL);
    EXCEPTION WHEN check_violation THEN
        RAISE EXCEPTION 'deleted tasks exist: remove them before migrating down'
            USING ERRCODE = 'check_violation', CONSTRAINT = 'tasks_deleted_down_check', TABLE = 'tasks';
    END;
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE UPDATE (paused_at, deleted_at, deleted_by) ON public.tasks FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

DROP INDEX public.tasks_paused_idx;
DROP INDEX public.tasks_deleted_by_idx;
ALTER TABLE public.tasks DROP CONSTRAINT tasks_deleted_by_fkey;
ALTER TABLE public.tasks DROP CONSTRAINT tasks_deleted_by_shape;
ALTER TABLE public.tasks DROP CONSTRAINT tasks_paused_repeating;
ALTER TABLE public.tasks
    DROP COLUMN deleted_by,
    DROP COLUMN deleted_at,
    DROP COLUMN paused_at;
