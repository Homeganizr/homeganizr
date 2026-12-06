-- +goose Up
-- Deployment-level identity tables. They answer the questions asked before a
-- household is known: whose account is this email (sign-in, and whether an
-- email is free), whose session is this token, and how many wrong tries have
-- been made. They hold no household content, only what identifies a member (a
-- normalised email, a password hash, the member's and household's ids) and
-- counters under hashed keys.
--
-- credentials and sessions name members, so they get row-level security,
-- enabled and forced, like the household tables (00002). Their policies are
-- keyed on what the request presents, through transaction-local settings:
--   - app.household_id (set by the household transactor): a household's own
--     rows, to read and to write. This is how a household is created with its
--     first member's credentials and session, how a member's email is read,
--     and how a device signs out;
--   - app.sign_in_email (set by the identity transactor): the one credential
--     of the normalised email a sign-in or a creation was given, to read;
--   - app.session_token_hash (set by the identity transactor, in hex): the one
--     session whose token a request carries, to read, renew or end.
-- No setting, no row: the application role cannot list emails, password
-- hashes or sessions across households, and a credential or session can only
-- be inserted into the household the transaction is scoped to.
--
-- One function steps past the policies, as the tables' owner:
-- sweep_expired_sessions() deletes the sessions that have already ended, by
-- the database's own clock, and returns how many it deleted. It takes no
-- argument, so a caller cannot widen what it deletes: it never touches a
-- live session, reads nothing back, and its count says only how many
-- sessions of the whole deployment ended since the last sweep.
--
-- sign_in_throttles and rate_limits hold only hashed keys and counters, name
-- no member and no household, and carry no row-level security.

-- How a member signs in. An email belongs to one member across the whole
-- deployment.
CREATE TABLE credentials (
    member_id     uuid PRIMARY KEY,
    household_id  uuid NOT NULL,
    -- Normalised by the server (trimmed and lower-cased), and stored and
    -- compared in that form only: uniqueness and lookups compare the stored
    -- text itself, which no collation or locale can change. The check refuses
    -- an email with a capital A to Z, which a writer that forgot to normalise
    -- would store. It lower-cases under the "C" collation (A to Z only), so it
    -- gives the same answer whatever the database's locale, and never refuses
    -- what the server's own lower-casing (Unicode, in Go) produced.
    email         text NOT NULL CHECK (email <> '' AND char_length(email) <= 254),
    CONSTRAINT credentials_email_lower CHECK (email = lower(email COLLATE "C")),
    -- argon2id, encoded with its parameters.
    password_hash text NOT NULL CHECK (password_hash LIKE '$argon2id$%'),
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT credentials_email_key UNIQUE (email),
    CONSTRAINT credentials_member_fkey FOREIGN KEY (household_id, member_id)
        REFERENCES members (household_id, id) ON DELETE CASCADE
);

CREATE INDEX credentials_household_idx ON credentials (household_id, member_id);

-- A signed-in device. Only the SHA-256 of the session's random value is
-- stored; the value itself is held by the device alone.
CREATE TABLE sessions (
    token_hash   bytea PRIMARY KEY CHECK (octet_length(token_hash) = 32),
    member_id    uuid NOT NULL,
    household_id uuid NOT NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    last_used_at timestamptz NOT NULL DEFAULT now(),
    expires_at   timestamptz NOT NULL,
    CONSTRAINT sessions_member_fkey FOREIGN KEY (household_id, member_id)
        REFERENCES members (household_id, id) ON DELETE CASCADE
);

CREATE INDEX sessions_member_idx ON sessions (household_id, member_id);
CREATE INDEX sessions_expires_at_idx ON sessions (expires_at);

ALTER TABLE credentials ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
ALTER TABLE sessions ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;

CREATE POLICY credentials_household ON credentials
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid)
    WITH CHECK (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);

CREATE POLICY credentials_sign_in ON credentials FOR SELECT
    USING (email = NULLIF(current_setting('app.sign_in_email', true), ''));

CREATE POLICY sessions_household ON sessions
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid)
    WITH CHECK (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);

CREATE POLICY sessions_presented_read ON sessions FOR SELECT
    USING (token_hash = decode(NULLIF(current_setting('app.session_token_hash', true), ''), 'hex'));

CREATE POLICY sessions_presented_renew ON sessions FOR UPDATE
    USING (token_hash = decode(NULLIF(current_setting('app.session_token_hash', true), ''), 'hex'))
    WITH CHECK (token_hash = decode(NULLIF(current_setting('app.session_token_hash', true), ''), 'hex'));

CREATE POLICY sessions_presented_end ON sessions FOR DELETE
    USING (token_hash = decode(NULLIF(current_setting('app.session_token_hash', true), ''), 'hex'));

-- The sweep, below, runs as the role that owns the tables (this one); these
-- two policies are for that role alone, never the application role.
CREATE POLICY sessions_sweep_read ON sessions FOR SELECT TO CURRENT_USER USING (true);
CREATE POLICY sessions_sweep_delete ON sessions FOR DELETE TO CURRENT_USER USING (true);

-- Deletes the sessions that have ended (expires_at at or before now), and
-- says how many. It runs as its owner, the tables' owner, so the application
-- role can sweep expired sessions without being able to see any. "Now" is the
-- database's transaction time, which a caller cannot move forward: the
-- function takes no argument, so whoever calls it, however often, can only
-- delete sessions that have really ended. It fixes its own search path and
-- names every object with its schema, so nothing the caller planted can run
-- inside it.
-- +goose StatementBegin
CREATE FUNCTION sweep_expired_sessions() RETURNS bigint
    LANGUAGE sql
    SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
    WITH gone AS (DELETE FROM public.sessions WHERE expires_at <= pg_catalog.now() RETURNING 1)
    SELECT pg_catalog.count(*) FROM gone
$$;
-- +goose StatementEnd

-- Wrong sign-in tries, per email and network address together, per network
-- address, and per email. The key is a SHA-256 of the kind and the values
-- (the normalised email, the address), never the values themselves, and a row
-- exists for an email whether or not an account has it. A row is written
-- only when a wrong try is counted; a refused try writes nothing. The app
-- caps the number of rows (counters.max-rows): once the table holds that
-- many, a try that would need a new row is refused instead.
CREATE TABLE sign_in_throttles (
    key             bytea PRIMARY KEY CHECK (octet_length(key) = 32),
    -- Wrong tries counted since counting_since.
    failures        integer NOT NULL DEFAULT 0 CHECK (failures >= 0),
    -- How many pauses so far: each one is longer.
    level           integer NOT NULL DEFAULT 0 CHECK (level >= 0),
    blocked_until   timestamptz,
    last_failure_at timestamptz,
    -- When the current count started (the first wrong try counted since the
    -- last reset).
    counting_since  timestamptz,
    updated_at      timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX sign_in_throttles_updated_at_idx ON sign_in_throttles (updated_at);

-- Fixed-window request counters (household creation per network address).
-- The key is a SHA-256 of the limit's name and the value. Capped by the app
-- like sign_in_throttles (counters.max-rows).
CREATE TABLE rate_limits (
    key          bytea PRIMARY KEY CHECK (octet_length(key) = 32),
    window_start timestamptz NOT NULL,
    hits         integer NOT NULL CHECK (hits >= 0)
);

CREATE INDEX rate_limits_window_start_idx ON rate_limits (window_start);

-- The block below builds statements from text and runs them as the migration
-- role: while it runs only pg_catalog is searched (see 00002), and every
-- object is named with its schema.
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
    -- Exactly the columns and commands the app uses. A credential is created
    -- with its member and read at sign-in and for the member's email; it is
    -- never changed or deleted by the app yet (a member's removal cascades).
    EXECUTE pg_catalog.format('GRANT SELECT (member_id, household_id, email, password_hash) ON public.credentials TO %I', app);
    EXECUTE pg_catalog.format('GRANT INSERT (member_id, household_id, email, password_hash, created_at, updated_at) ON public.credentials TO %I', app);
    -- A session is created, read, renewed and ended.
    EXECUTE pg_catalog.format('GRANT SELECT (token_hash, member_id, household_id, last_used_at, expires_at) ON public.sessions TO %I', app);
    EXECUTE pg_catalog.format('GRANT INSERT (token_hash, member_id, household_id, created_at, last_used_at, expires_at) ON public.sessions TO %I', app);
    EXECUTE pg_catalog.format('GRANT UPDATE (last_used_at, expires_at), DELETE ON public.sessions TO %I', app);
    -- Expired sessions are swept through the function alone.
    EXECUTE 'REVOKE ALL ON FUNCTION public.sweep_expired_sessions() FROM PUBLIC';
    EXECUTE pg_catalog.format('GRANT EXECUTE ON FUNCTION public.sweep_expired_sessions() TO %I', app);
    -- Counters are created, updated and swept.
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT, DELETE, UPDATE (failures, level, blocked_until, last_failure_at, counting_since, updated_at) ON public.sign_in_throttles TO %I', app);
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT, DELETE, UPDATE (window_start, hits) ON public.rate_limits TO %I', app);
END
$$;
-- +goose StatementEnd

-- Back to the usual search path for what runs after this file in the same
-- transaction (goose records the migration).
SET LOCAL search_path TO DEFAULT;

-- +goose Down
SET LOCAL search_path = pg_catalog, pg_temp;
DROP TABLE public.rate_limits;
DROP TABLE public.sign_in_throttles;
DROP FUNCTION public.sweep_expired_sessions();
DROP TABLE public.sessions;
DROP TABLE public.credentials;
SET LOCAL search_path TO DEFAULT;
