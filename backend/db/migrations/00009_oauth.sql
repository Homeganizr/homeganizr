-- +goose Up
-- Assistants that a member connects with OAuth: the member gives the assistant
-- the address of the server, signs in on a page of the server and approves.
-- Agent tokens stay as they are, and nobody is connected after an upgrade.

-- An assistant that acts for a member. It holds two secrets, of which only
-- hashes are here: an access token, good for an hour, that its calls carry, and
-- a refresh token that gets it the next pair. A refresh token has two halves.
-- family_hash is of the half that stays the same as long as the connection
-- lasts, and refresh_hash of the half that is new each time: a request with the
-- right first half and another second one shows a refresh token that was used
-- before, so somebody else may hold a copy, and the connection is ended. The
-- answer to a refresh can get lost, so the token used last still gets the same
-- pair again for a moment: used_refresh_hash is its hash, rotated_at when it was
-- used, and rotation_salt what the pair was made from together with it. The salt
-- without that token is worth nothing.
--
-- expires_at is the end of the connection whatever happens, and
-- refresh_expires_at its end if it is not used before. A connection that was
-- ended keeps its row. client_name is what the assistant calls itself, which
-- nobody checked. client_site is the host its description was read from, and is
-- NULL for one that described itself.
CREATE TABLE oauth_connections (
    id                 uuid PRIMARY KEY,
    member_id          uuid NOT NULL REFERENCES members (id),
    client_id          text NOT NULL CHECK (char_length(client_id) BETWEEN 1 AND 2048),
    client_name        text NOT NULL CHECK (char_length(client_name) BETWEEN 1 AND 60),
    client_site        text CHECK (char_length(client_site) BETWEEN 1 AND 253),
    access             text NOT NULL CHECK (access IN ('read', 'read_write')),
    tools              text[] NOT NULL,
    family_hash        bytea NOT NULL UNIQUE CHECK (octet_length(family_hash) = 32),
    refresh_hash       bytea NOT NULL CHECK (octet_length(refresh_hash) = 32),
    refresh_expires_at timestamptz NOT NULL,
    used_refresh_hash  bytea CHECK (octet_length(used_refresh_hash) = 32),
    rotation_salt      bytea CHECK (octet_length(rotation_salt) = 32),
    rotated_at         timestamptz CHECK (isfinite(rotated_at)),
    access_hash        bytea NOT NULL UNIQUE CHECK (octet_length(access_hash) = 32),
    access_expires_at  timestamptz NOT NULL,
    created_at         timestamptz NOT NULL CHECK (isfinite(created_at)),
    expires_at         timestamptz NOT NULL CHECK (isfinite(expires_at)),
    last_used_at       timestamptz CHECK (isfinite(last_used_at)),
    revoked_at         timestamptz CHECK (isfinite(revoked_at)),
    CONSTRAINT oauth_connections_lifetime CHECK (expires_at > created_at AND expires_at - created_at <= interval '365 days'),
    CONSTRAINT oauth_connections_tokens_end CHECK (
        refresh_expires_at > created_at AND refresh_expires_at <= expires_at
        AND access_expires_at > created_at AND access_expires_at <= expires_at),
    CONSTRAINT oauth_connections_rotation_shape CHECK (
        (used_refresh_hash IS NULL) = (rotated_at IS NULL) AND (rotation_salt IS NULL) = (rotated_at IS NULL)),
    CONSTRAINT oauth_connections_tools_names CHECK (
        cardinality(tools) BETWEEN 1 AND 200
        AND array_ndims(tools) = 1
        AND array_position(tools, NULL) IS NULL
        AND array_to_string(tools, ',') ~ '^[a-z][a-z0-9_]{0,63}(,[a-z][a-z0-9_]{0,63})*$'
        AND cardinality(string_to_array(array_to_string(tools, ','), ',')) = cardinality(tools))
);
CREATE INDEX oauth_connections_member_idx ON oauth_connections (member_id, created_at DESC);

-- A member who signed in on the approval page, and what the assistant asked.
-- The browser holds two random values, one in the page and one in a cookie, and
-- only their hashes are here. client_name is NULL until the server has read who
-- the assistant says it is. An approval writes the access the member gave and a
-- code, which the assistant exchanges once for its tokens: connection_id is then
-- what it got. The row is deleted when the member refuses, and once it has run
-- out.
CREATE TABLE oauth_approvals (
    proof_hash      bytea PRIMARY KEY CHECK (octet_length(proof_hash) = 32),
    cookie_hash     bytea NOT NULL CHECK (octet_length(cookie_hash) = 32),
    member_id       uuid NOT NULL REFERENCES members (id),
    client_id       text NOT NULL CHECK (char_length(client_id) BETWEEN 1 AND 2048),
    client_name     text CHECK (char_length(client_name) BETWEEN 1 AND 60),
    client_site     text CHECK (char_length(client_site) BETWEEN 1 AND 253),
    return_to       text NOT NULL CHECK (char_length(return_to) BETWEEN 1 AND 2048),
    state           text NOT NULL CHECK (char_length(state) <= 2048),
    code_challenge  text NOT NULL CHECK (code_challenge ~ '^[A-Za-z0-9_-]{43}$'),
    asked           text NOT NULL CHECK (asked IN ('read', 'read_write')),
    created_at      timestamptz NOT NULL CHECK (isfinite(created_at)),
    expires_at      timestamptz NOT NULL,
    access          text CHECK (access IN ('read', 'read_write')),
    code_hash       bytea UNIQUE CHECK (octet_length(code_hash) = 32),
    code_expires_at timestamptz CHECK (isfinite(code_expires_at)),
    connection_id   uuid REFERENCES oauth_connections (id) ON DELETE CASCADE,
    CONSTRAINT oauth_approvals_lifetime CHECK (expires_at > created_at AND expires_at <= created_at + interval '1 hour'),
    CONSTRAINT oauth_approvals_approved_shape CHECK (
        (access IS NULL) = (code_hash IS NULL) AND (code_expires_at IS NULL) = (code_hash IS NULL)
        AND (code_hash IS NULL OR client_name IS NOT NULL)
        AND (connection_id IS NULL OR code_hash IS NOT NULL)),
    CONSTRAINT oauth_approvals_never_more CHECK (asked = 'read_write' OR access IS DISTINCT FROM 'read_write')
);
CREATE INDEX oauth_approvals_member_idx ON oauth_approvals (member_id);
CREATE INDEX oauth_approvals_expires_at_idx ON oauth_approvals (expires_at);
CREATE INDEX oauth_approvals_connection_idx ON oauth_approvals (connection_id) WHERE connection_id IS NOT NULL;

CREATE TRIGGER oauth_connections_live_member AFTER INSERT OR UPDATE OF member_id ON oauth_connections
    FOR EACH ROW EXECUTE FUNCTION require_live_member('member_id');
CREATE TRIGGER oauth_approvals_live_member AFTER INSERT OR UPDATE OF member_id ON oauth_approvals
    FOR EACH ROW EXECUTE FUNCTION require_live_member('member_id');

-- +goose StatementBegin
CREATE FUNCTION oauth_connections_end_is_final() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.revoked_at IS NOT NULL THEN
        RAISE EXCEPTION 'a connection that was ended stays ended'
            USING ERRCODE = 'check_violation', TABLE = 'oauth_connections', COLUMN = 'revoked_at';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER oauth_connections_end_is_final BEFORE UPDATE ON oauth_connections
    FOR EACH ROW EXECUTE FUNCTION oauth_connections_end_is_final();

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
                public.oauth_approvals, public.oauth_connections,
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
        public.oauth_approvals, public.oauth_connections,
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
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON oauth_connections, oauth_approvals TO %I', app);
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
DROP TABLE oauth_approvals;
DROP TABLE oauth_connections;
DROP FUNCTION oauth_connections_end_is_final();
