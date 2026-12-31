-- +goose Up
-- Two-step sign-in. A member who has it on signs in with their password and
-- then with a code that an authenticator app makes from a secret it shares with
-- the server. No row, or a row that is not confirmed: the member signs in with
-- their password alone, so nobody has it on after an upgrade.
--
-- One row for each member at most. It starts as a set-up that waits for its
-- first code until expires_at, and is on once confirmed_at is written. The
-- secret has to be kept as it is: the server makes the codes from it to compare
-- them. last_step is the time step of the last code that was accepted: only a
-- later one is accepted, so that no code is used twice. wrong_codes is how many
-- wrong codes of the app were given since the last right one, whoever gave them
-- and from wherever, and codes_wait_until is when the next one is looked at
-- after too many. The row is deleted when two-step sign-in is turned off, and
-- with it all that hangs on it.
CREATE TABLE two_step (
    member_id    uuid PRIMARY KEY REFERENCES members (id),
    secret       bytea NOT NULL CHECK (octet_length(secret) = 20),
    created_at   timestamptz NOT NULL CHECK (isfinite(created_at)),
    expires_at   timestamptz,
    confirmed_at timestamptz CHECK (isfinite(confirmed_at)),
    last_step    bigint NOT NULL DEFAULT 0 CHECK (last_step >= 0),
    wrong_codes  integer NOT NULL DEFAULT 0 CHECK (wrong_codes >= 0),
    codes_wait_until timestamptz CHECK (isfinite(codes_wait_until)),
    CONSTRAINT two_step_waits_or_is_on CHECK ((expires_at IS NULL) = (confirmed_at IS NOT NULL)),
    CONSTRAINT two_step_setup_lifetime CHECK (expires_at > created_at AND expires_at <= created_at + interval '1 hour')
);
CREATE INDEX two_step_expires_at_idx ON two_step (expires_at) WHERE expires_at IS NOT NULL;

-- The codes that open the account when the authenticator app is gone, as hashes
-- only. A code that was used is deleted.
CREATE TABLE recovery_codes (
    member_id uuid NOT NULL REFERENCES two_step (member_id) ON DELETE CASCADE,
    code_hash bytea NOT NULL CHECK (octet_length(code_hash) = 32),
    PRIMARY KEY (member_id, code_hash)
);

-- A right password given by a member who has two-step sign-in on. It is no
-- session: it only lets the browser that gave the password send the code. The
-- browser holds two random values, one it sends in the request and one in a
-- cookie, and only their hashes are here. device_id is the remembered device
-- the password was given from, if any. The row is deleted once it was used,
-- after too many wrong codes, and once it has run out.
CREATE TABLE second_steps (
    proof_hash  bytea PRIMARY KEY CHECK (octet_length(proof_hash) = 32),
    cookie_hash bytea NOT NULL CHECK (octet_length(cookie_hash) = 32),
    member_id   uuid NOT NULL REFERENCES two_step (member_id) ON DELETE CASCADE,
    device_id   uuid REFERENCES devices (id) ON DELETE CASCADE,
    failures    integer NOT NULL DEFAULT 0 CHECK (failures >= 0),
    created_at  timestamptz NOT NULL CHECK (isfinite(created_at)),
    expires_at  timestamptz NOT NULL,
    CONSTRAINT second_steps_lifetime CHECK (expires_at > created_at AND expires_at <= created_at + interval '1 hour')
);
CREATE INDEX second_steps_member_id_idx ON second_steps (member_id);
CREATE INDEX second_steps_device_id_idx ON second_steps (device_id) WHERE device_id IS NOT NULL;
CREATE INDEX second_steps_expires_at_idx ON second_steps (expires_at);

CREATE TRIGGER two_step_live_member AFTER INSERT OR UPDATE OF member_id ON two_step
    FOR EACH ROW EXECUTE FUNCTION require_live_member('member_id');

-- The household of a demo is erased with the new tables. The rest of the
-- function is as it was.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION demo_erase_household() RETURNS void LANGUAGE plpgsql SECURITY DEFINER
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
                public.two_step, public.recovery_codes, public.second_steps,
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
        public.second_steps, public.recovery_codes, public.two_step,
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

-- +goose StatementBegin
DO $$
DECLARE
    app text := current_setting('homeganizr.app_role');
BEGIN
    IF app = CURRENT_USER THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON two_step, second_steps TO %I', app);
    EXECUTE format('GRANT SELECT, INSERT, DELETE ON recovery_codes TO %I', app);
END
$$;
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION demo_erase_household() RETURNS void LANGUAGE plpgsql SECURITY DEFINER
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
DROP TABLE second_steps;
DROP TABLE recovery_codes;
DROP TABLE two_step;
