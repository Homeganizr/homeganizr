-- +goose Up
-- Tasks that repeat on the calendar, the miss policy, and what the job that
-- brings tasks up to date (rolls them forward) needs.
--
-- The calendar kind is added the way 00006_tasks.sql says a later kind is
-- added: nullable columns of its own (ALTER TABLE ... ADD COLUMN rewrites
-- nothing), a widened kind check and a shape check for the new columns.
-- Nothing is stored as JSON.

-- The rule: a pattern, its "every N", and the fields of that pattern, counted
-- from a date. Set exactly when the kind is calendar; of the pattern's own
-- fields, exactly those of the pattern are set.
ALTER TABLE public.tasks
    -- The shape of the rule.
    ADD COLUMN calendar_pattern      text CHECK (calendar_pattern IN ('interval', 'weekdays', 'day_of_month', 'nth_weekday')),
    -- The N of "every N": in calendar_unit for interval, in weeks for
    -- weekdays, in months for day_of_month and nth_weekday. 1 to 999.
    ADD COLUMN calendar_every        integer CHECK (calendar_every BETWEEN 1 AND 999),
    -- interval only: the unit of the interval.
    ADD COLUMN calendar_unit         text CHECK (calendar_unit IN ('days', 'weeks', 'months', 'years')),
    -- weekdays only: the chosen weekdays, as a set of bits, Monday the
    -- lowest (1 Monday, 2 Tuesday, 4 Wednesday, ... 64 Sunday). At least one.
    -- The order the weekdays were chosen in is not a schedule's: it is not
    -- kept.
    ADD COLUMN calendar_weekdays     smallint CHECK (calendar_weekdays BETWEEN 1 AND 127),
    -- day_of_month only: the day, 1 to 31 (the last day of a shorter month
    -- is used).
    ADD COLUMN calendar_day_of_month smallint CHECK (calendar_day_of_month BETWEEN 1 AND 31),
    -- nth_weekday only: first to fourth (1 to 4), or last (-1), and which
    -- weekday.
    ADD COLUMN calendar_ordinal      smallint CHECK (calendar_ordinal IN (1, 2, 3, 4, -1)),
    ADD COLUMN calendar_weekday      text CHECK (calendar_weekday IN ('monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday')),
    -- The counted-from date, which anchors the cycle. It may be in the past.
    -- A real day, never infinity.
    ADD COLUMN calendar_from         date CHECK (isfinite(calendar_from)),
    -- What happens when an occurrence's day passes and nobody completed it:
    -- it disappears at the end of its day (auto_discard), or stays until a
    -- member handles it (stays_until_handled). Every task has one. Tasks
    -- that existed before this migration stayed until handled, so that is
    -- the default; the app sets it on every task it writes.
    ADD COLUMN miss_policy           text NOT NULL DEFAULT 'stays_until_handled'
        CONSTRAINT tasks_miss_policy_check CHECK (miss_policy IN ('auto_discard', 'stays_until_handled'));

-- A one-off task with no date has no day to pass: it always stays until
-- handled, and is stored so. Every task that existed before this migration
-- stays until handled, so the check holds for each.
ALTER TABLE public.tasks ADD CONSTRAINT tasks_undated_one_off_stays
    CHECK (one_off_mode IS DISTINCT FROM 'no_date' OR miss_policy = 'stays_until_handled');

ALTER TABLE public.tasks DROP CONSTRAINT tasks_schedule_kind_check;
ALTER TABLE public.tasks ADD CONSTRAINT tasks_schedule_kind_check CHECK (schedule_kind IN ('one_off', 'after_completion', 'calendar'));

-- The pattern, its N and its counted-from date are set together, and
-- exactly for this kind; each pattern's own field is set exactly for that
-- pattern (tasks_one_off_shape and tasks_after_completion_shape keep the
-- other kinds' columns to their kinds).
ALTER TABLE public.tasks ADD CONSTRAINT tasks_calendar_shape CHECK (
    (schedule_kind = 'calendar') = (calendar_pattern IS NOT NULL)
    AND (calendar_pattern IS NOT NULL) = (calendar_every IS NOT NULL)
    AND (calendar_pattern IS NOT NULL) = (calendar_from IS NOT NULL)
    AND (calendar_unit IS NOT NULL) = (calendar_pattern IS NOT DISTINCT FROM 'interval')
    AND (calendar_weekdays IS NOT NULL) = (calendar_pattern IS NOT DISTINCT FROM 'weekdays')
    AND (calendar_day_of_month IS NOT NULL) = (calendar_pattern IS NOT DISTINCT FROM 'day_of_month')
    AND (calendar_ordinal IS NOT NULL) = (calendar_pattern IS NOT DISTINCT FROM 'nth_weekday')
    AND (calendar_weekday IS NOT NULL) = (calendar_pattern IS NOT DISTINCT FROM 'nth_weekday')
);

-- An end date belongs to a repeating task, and is never before its first due
-- date or its counted-from date (widened from 00007, as it foresaw).
ALTER TABLE public.tasks DROP CONSTRAINT tasks_schedule_end_shape;
ALTER TABLE public.tasks ADD CONSTRAINT tasks_schedule_end_shape CHECK (
    schedule_end IS NULL
    OR (schedule_kind = 'after_completion' AND schedule_end >= after_completion_first_due)
    OR (schedule_kind = 'calendar' AND schedule_end >= calendar_from)
);

-- An occurrence expires at the end of its own day: it has a date (an
-- undated one-off never expires), and the day recorded for it is that date.
-- occurrences_expired_by_nobody (00006) already keeps it from naming a
-- member. No occurrence was expired before this migration, so the check
-- holds for every existing row.
ALTER TABLE public.occurrences ADD CONSTRAINT occurrences_expired_on_its_day
    CHECK (state <> 'expired' OR (due IS NOT NULL AND acted_on = due));

-- When the household's tasks are next to be brought up to date: the start of
-- its next day, in its time zone, as the app computes it (a day can start at
-- another time than midnight, when the clocks jump at midnight). The job that
-- rolls tasks forward looks for the households whose time has come (below),
-- brings their tasks up to date, then moves this to the start of the next
-- day. Every write to a task also brings that task up to date, so between
-- two day changes nothing else is due. A new household is due at once (the
-- default), and so is every household that existed before this migration,
-- which costs one quick pass each. Nothing here is the household's content:
-- it is a time the app derives, and losing it loses nothing. It is a real
-- instant, never infinity; the app never writes it more than four days
-- ahead (SetRollForwardAt in the queries), so a wrong far-future value
-- written by the app is bounded to four days ahead: it is not brought back
-- nearer by a later write.
ALTER TABLE public.households ADD COLUMN roll_forward_at timestamptz NOT NULL DEFAULT now()
    CONSTRAINT households_roll_forward_at_finite CHECK (isfinite(roll_forward_at));

-- What the job reads: the households whose time has come, soonest first,
-- in the function's order (households of one time zone share an instant).
CREATE INDEX households_roll_forward_at_idx ON public.households (roll_forward_at, id);

-- The function below runs as the role that owns the tables (this one), which
-- the forced row-level security does not exempt: this policy lets that role
-- alone read the households that are due, never the application role.
CREATE POLICY households_roll_forward_read ON public.households FOR SELECT
    TO CURRENT_USER USING (roll_forward_at <= pg_catalog.statement_timestamp());

-- The households whose tasks are due to be brought up to date: at most 1000
-- of their ids, soonest first, and nothing else about them. It runs as its
-- owner, so the application role, which can read no household but the one
-- of its transaction, can find which households the job must visit without
-- being able to see any of them; each is then visited in a household
-- transaction of its own, under the usual row-level security. "Now" is the
-- database's clock, which a caller cannot move forward: the function takes no
-- argument, so it can never be asked for households that are not due yet. It
-- fixes its own search path and names every object with its schema, so
-- nothing the caller planted can run inside it. Inside a household
-- transaction (app.household_id set) it answers nothing, as the invites'
-- presented lookup does: only a transaction that names no household may ask.
-- +goose StatementBegin
CREATE FUNCTION public.households_to_roll_forward() RETURNS SETOF uuid
    LANGUAGE sql
    STABLE
    SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
    SELECT id FROM public.households
    WHERE roll_forward_at <= pg_catalog.statement_timestamp()
        AND NULLIF(pg_catalog.current_setting('app.household_id', true), '') IS NULL
    ORDER BY roll_forward_at, id
    LIMIT 1000
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION public.households_to_roll_forward() FROM PUBLIC;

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
    EXECUTE pg_catalog.format('GRANT UPDATE (calendar_pattern, calendar_every, calendar_unit, calendar_weekdays, calendar_day_of_month, '
        'calendar_ordinal, calendar_weekday, calendar_from, miss_policy) ON public.tasks TO %I', app);
    -- The job moves the household's next roll forward on, in a household
    -- transaction (so only its own household's row).
    EXECUTE pg_catalog.format('GRANT UPDATE (roll_forward_at) ON public.households TO %I', app);
    EXECUTE pg_catalog.format('GRANT EXECUTE ON FUNCTION public.households_to_roll_forward() TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- Takes back the rights, the function, the policy, the index, the columns
-- and the checks above.
--
-- It refuses while a task that repeats on the calendar exists, or a task
-- whose miss policy is auto-discard, rather than lose them: change or remove
-- those tasks first. Each refusal comes from a check (which sees every row
-- whatever the row-level security; a SELECT by the migration role might not),
-- turned into an error that says so. Expired occurrences are kept: their
-- state existed before (00006); only the check on their day goes. The time of
-- each household's next roll forward is dropped: it is derived, and nothing
-- reads it below this migration.
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    BEGIN
        ALTER TABLE public.tasks DROP CONSTRAINT tasks_schedule_kind_check;
        ALTER TABLE public.tasks ADD CONSTRAINT tasks_schedule_kind_check CHECK (schedule_kind IN ('one_off', 'after_completion'));
    EXCEPTION WHEN check_violation THEN
        -- The constraint and the table are named too: the app's log shows
        -- those, never a database message.
        RAISE EXCEPTION 'tasks that repeat on the calendar exist: remove them before migrating down'
            USING ERRCODE = 'check_violation', CONSTRAINT = 'tasks_schedule_kind_check', TABLE = 'tasks';
    END;
    BEGIN
        -- Dropped with its column below.
        ALTER TABLE public.tasks ADD CONSTRAINT tasks_miss_policy_down_check CHECK (miss_policy = 'stays_until_handled');
    EXCEPTION WHEN check_violation THEN
        RAISE EXCEPTION 'tasks with the auto-discard miss policy exist: change them before migrating down'
            USING ERRCODE = 'check_violation', CONSTRAINT = 'tasks_miss_policy_down_check', TABLE = 'tasks';
    END;
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE EXECUTE ON FUNCTION public.households_to_roll_forward() FROM %I', app);
        EXECUTE pg_catalog.format('REVOKE UPDATE (roll_forward_at) ON public.households FROM %I', app);
        EXECUTE pg_catalog.format('REVOKE UPDATE (calendar_pattern, calendar_every, calendar_unit, calendar_weekdays, calendar_day_of_month, '
            'calendar_ordinal, calendar_weekday, calendar_from, miss_policy) ON public.tasks FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

DROP FUNCTION public.households_to_roll_forward();
DROP POLICY households_roll_forward_read ON public.households;
DROP INDEX public.households_roll_forward_at_idx;
ALTER TABLE public.households DROP COLUMN roll_forward_at;

ALTER TABLE public.occurrences DROP CONSTRAINT occurrences_expired_on_its_day;

ALTER TABLE public.tasks DROP CONSTRAINT tasks_schedule_end_shape;
ALTER TABLE public.tasks ADD CONSTRAINT tasks_schedule_end_shape CHECK (
    schedule_end IS NULL
    OR (schedule_kind = 'after_completion' AND schedule_end >= after_completion_first_due)
);
ALTER TABLE public.tasks DROP CONSTRAINT tasks_calendar_shape;
ALTER TABLE public.tasks DROP CONSTRAINT tasks_undated_one_off_stays;
ALTER TABLE public.tasks
    DROP COLUMN miss_policy,
    DROP COLUMN calendar_from,
    DROP COLUMN calendar_weekday,
    DROP COLUMN calendar_ordinal,
    DROP COLUMN calendar_day_of_month,
    DROP COLUMN calendar_weekdays,
    DROP COLUMN calendar_unit,
    DROP COLUMN calendar_every,
    DROP COLUMN calendar_pattern;
