-- +goose Up
-- A demo server (demo.mode) fills an empty database with a household of its
-- own, and puts it back to how it began at each reset. demo_seeded_at says
-- that the household is such a one, and when it was last filled: it is given
-- when the household is created, and never after, so that the household of a
-- normal server cannot become one that a reset erases. NULL on every normal
-- server.
ALTER TABLE household ADD COLUMN demo_seeded_at timestamptz
    CONSTRAINT household_demo_seeded_at_finite CHECK (isfinite(demo_seeded_at));

-- +goose StatementBegin
CREATE FUNCTION household_demo_marker_is_final() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'whether a household is a demo is decided when it is created'
        USING ERRCODE = 'check_violation', TABLE = 'household', CONSTRAINT = 'household_demo_marker_is_final';
END
$$;
-- +goose StatementEnd
CREATE TRIGGER household_demo_marker_is_final BEFORE UPDATE ON household
    FOR EACH ROW WHEN (OLD.demo_seeded_at IS DISTINCT FROM NEW.demo_seeded_at) EXECUTE FUNCTION household_demo_marker_is_final();

-- Erases the household of a demo with everything in it. The application role
-- may delete neither, so this runs with the rights of the tables' owner, and
-- it looks for itself, with every table locked, that the household is a
-- demo's: any other is refused. On an empty database it does nothing.
--
-- A request that was reading goes on after it, in the snapshot it had. That
-- snapshot still holds deleted rows, but a truncated table is empty in it. So
-- what a request cannot do without is deleted: the household, its people,
-- places and tasks. The rest is truncated, since many of its foreign keys
-- have no index that a deletion could use. The sessions are among it: such a
-- request ends as one that is not signed in any more.
--
-- It waits a short time only for each table, then lets go of all of them and
-- tries again: a change in progress is never ended by the database as one side
-- of a deadlock. After about four seconds it gives up (lock_not_available).
--
-- The files of the pictures are left to the job that erases them.
--
-- A new table must be locked and emptied too (a new migration replaces the
-- function): a test fails until it is.
-- +goose StatementBegin
CREATE FUNCTION demo_erase_household() RETURNS void LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, public, pg_temp
    SET lock_timeout = '300ms'
AS $$
DECLARE
    give_up timestamptz := clock_timestamp() + interval '4 seconds';
BEGIN
    LOOP
        BEGIN
            LOCK TABLE public.household, public.members, public.credentials, public.devices, public.sessions,
                public.password_resets, public.email_changes, public.invites, public.agent_tokens,
                public.places, public.items, public.pictures, public.picture_erasures,
                public.tasks, public.occurrences, public.task_items, public.task_places, public.task_steps, public.step_ticks
                IN ACCESS EXCLUSIVE MODE;
            EXIT;
        EXCEPTION WHEN lock_not_available OR deadlock_detected THEN
            IF clock_timestamp() >= give_up THEN
                RAISE;
            END IF;
            PERFORM pg_sleep(0.05);
        END;
    END LOOP;

    IF EXISTS (SELECT 1 FROM public.household WHERE demo_seeded_at IS NULL)
        OR (NOT EXISTS (SELECT 1 FROM public.household) AND EXISTS (SELECT 1 FROM public.members)) THEN
        RAISE EXCEPTION 'the database holds a household that is not a demo'
            USING ERRCODE = 'object_not_in_prerequisite_state';
    END IF;

    INSERT INTO public.picture_erasures (storage_key, due_at)
        SELECT storage_key, '-infinity' FROM public.pictures
        ON CONFLICT (storage_key) DO UPDATE SET due_at = '-infinity';
    TRUNCATE public.step_ticks, public.task_steps, public.task_places, public.task_items, public.pictures, public.items,
        public.sessions, public.devices, public.password_resets, public.email_changes, public.invites, public.agent_tokens;
    -- What refers to a row goes before it.
    DELETE FROM public.occurrences;
    DELETE FROM public.tasks;
    DELETE FROM public.places;
    DELETE FROM public.credentials;
    DELETE FROM public.members;
    DELETE FROM public.household;
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION demo_erase_household() FROM PUBLIC;

-- +goose StatementBegin
DO $$
DECLARE
    app text := current_setting('homeganizr.app_role');
BEGIN
    IF app = CURRENT_USER THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    EXECUTE format('GRANT EXECUTE ON FUNCTION demo_erase_household() TO %I', app);
END
$$;
-- +goose StatementEnd

-- +goose Down
DROP FUNCTION demo_erase_household;
DROP TRIGGER household_demo_marker_is_final ON household;
DROP FUNCTION household_demo_marker_is_final;
ALTER TABLE household DROP COLUMN demo_seeded_at;
