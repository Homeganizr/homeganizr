-- +goose Up
-- Deployment-level identity tables. They answer the questions asked before a
-- household is known: whose account is this email (sign-in, and whether an
-- email is free), whose session is this token, and how many wrong tries a
-- network address or an email has made. They are not household data: they
-- hold no household content, only what identifies a member (a normalised
-- email, a password hash, the member's and household's ids) and counters. So
-- they carry no row-level security, and households and members (00002) stay
-- forced. They are reached only through their own repositories and their own
-- non-tenant transaction helper, and the application role gets the narrowest
-- rights each table needs.

-- How a member signs in. An email belongs to one member across the whole
-- deployment.
CREATE TABLE credentials (
    member_id     uuid PRIMARY KEY,
    household_id  uuid NOT NULL,
    -- Normalised by the server: trimmed and lower-cased.
    email         text NOT NULL CHECK (email <> '' AND char_length(email) <= 254),
    -- argon2id, encoded with its parameters.
    password_hash text NOT NULL CHECK (password_hash LIKE '$argon2id$%'),
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT credentials_member_fkey FOREIGN KEY (household_id, member_id)
        REFERENCES members (household_id, id) ON DELETE CASCADE
);

-- Unique without regard to case, whatever the server stored: lookups compare
-- lower(email) and use this index.
CREATE UNIQUE INDEX credentials_email_key ON credentials (lower(email));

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

-- Wrong sign-in tries, per email and per network address. The key is a
-- SHA-256 of the kind and the value (the normalised email, or the address),
-- never the value itself, and a row exists for an email whether or not an
-- account has it.
CREATE TABLE sign_in_throttles (
    key             bytea PRIMARY KEY CHECK (octet_length(key) = 32),
    -- Wrong tries since the last pause, the last success or the last quiet
    -- period.
    failures        integer NOT NULL DEFAULT 0 CHECK (failures >= 0),
    -- How many pauses in a row so far: each one is longer.
    level           integer NOT NULL DEFAULT 0 CHECK (level >= 0),
    blocked_until   timestamptz,
    last_failure_at timestamptz,
    updated_at      timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX sign_in_throttles_updated_at_idx ON sign_in_throttles (updated_at);

-- Fixed-window request counters (household creation per network address).
-- The key is a SHA-256 of the limit's name and the value.
CREATE TABLE rate_limits (
    key          bytea PRIMARY KEY CHECK (octet_length(key) = 32),
    window_start timestamptz NOT NULL,
    hits         integer NOT NULL CHECK (hits >= 0)
);

CREATE INDEX rate_limits_window_start_idx ON rate_limits (window_start);

-- +goose StatementBegin
DO $$
DECLARE
    app text := current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NULL OR app = '' OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = app) THEN
        RAISE EXCEPTION 'the application role does not exist: create it before migrating'
            USING ERRCODE = 'undefined_object';
    END IF;
    IF app = current_user THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    -- A credential is created with its member and read at sign-in; it is
    -- never changed or deleted by the app yet (a member's removal cascades).
    EXECUTE format('GRANT SELECT, INSERT ON credentials TO %I', app);
    -- A session is created, read, renewed and ended.
    EXECUTE format('GRANT SELECT, INSERT, DELETE, UPDATE (last_used_at, expires_at) ON sessions TO %I', app);
    -- Counters are created, updated and swept.
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON sign_in_throttles TO %I', app);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON rate_limits TO %I', app);
END
$$;
-- +goose StatementEnd

-- +goose Down
DROP TABLE rate_limits;
DROP TABLE sign_in_throttles;
DROP TABLE sessions;
DROP TABLE credentials;
