-- +goose Up
-- An optional time of day on a task, and each member's choice of time format.
--
-- The time belongs to the task, not to an occurrence: every occurrence of a
-- repeating task has the same one. It is an indication that orders a task
-- among those of its day; nothing in the database depends on it. The time
-- format is how the app writes a time for one member; while it is NULL, it
-- follows the member's language.

-- A wall-clock time in the household's time zone, to the minute: no seconds
-- or fractions, and never 24:00 (which PostgreSQL's time accepts). NULL for
-- none.
ALTER TABLE public.tasks ADD COLUMN time_of_day time
    CONSTRAINT tasks_time_of_day_minute CHECK (
        time_of_day < '24:00' AND pg_catalog.date_part('second', time_of_day) = 0
    );

-- A one-off task with no date has no day, so it cannot have a time within
-- it. No task has a time yet, so the check holds for every existing row.
ALTER TABLE public.tasks ADD CONSTRAINT tasks_undated_one_off_no_time
    CHECK (one_off_mode IS DISTINCT FROM 'no_date' OR time_of_day IS NULL);

-- The member's time format (TimeFormat in the API contract): h12 or h24. NULL
-- until they choose one: it then follows their language.
ALTER TABLE public.members ADD COLUMN time_format text
    CONSTRAINT members_time_format_check CHECK (time_format IN ('h12', 'h24'));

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
    -- A task's time is written on creation (INSERT, granted on the whole
    -- table in 00006) and on edit; a member's time format only by an edit of
    -- their own settings (their row is created by INSERT, granted on the
    -- whole table in 00002, and starts without one).
    EXECUTE pg_catalog.format('GRANT UPDATE (time_of_day) ON public.tasks TO %I', app);
    EXECUTE pg_catalog.format('GRANT UPDATE (time_format) ON public.members TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- Takes back the rights, the checks and the columns above.
--
-- It does not refuse while tasks have a time or members a time format: both
-- are dropped. A time of day is only an indication that orders a task within
-- its day, and a time format a way of writing times; below this migration the
-- app has neither, and every task keeps its date, its schedule and its
-- occurrences.
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE UPDATE (time_format) ON public.members FROM %I', app);
        EXECUTE pg_catalog.format('REVOKE UPDATE (time_of_day) ON public.tasks FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

ALTER TABLE public.members DROP COLUMN time_format;
ALTER TABLE public.tasks DROP CONSTRAINT tasks_undated_one_off_no_time;
ALTER TABLE public.tasks DROP COLUMN time_of_day;
