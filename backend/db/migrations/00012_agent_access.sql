-- +goose Up
-- Agent access: the household's limits on agents, and the members' personal
-- access tokens (docs/product.md, "Agent access").
--
-- The limits are two columns of households: whether agents may use the
-- household at all, and the tools it switches off. A tool not in the list is
-- allowed, so a tool added to the app later arrives allowed. Only the owner
-- changes them; the service checks it.
--
-- agent_tokens is household data under the rules of 00002: row-level
-- security, enabled and forced, lets a household transaction see and write
-- only its own household's tokens. Like a session (00003) and an invite
-- (00008), one question is asked before any household is known: whose token
-- is this. It is answered in an identity transaction (no household set) that
-- presents the token's hash in app.agent_token_hash, and sees that one row
-- and nothing else. No setting, no row: no code path can list tokens or
-- their hashes across households.
--
-- Only the SHA-256 of a token's random value is stored; the value is shown
-- to the member once. A token is never deleted by the app: revoking marks it
-- (revoked_at, revoked_by) and an expired one stays as it is, like
-- everything a member deletes. The rows go only with their member: members
-- are deleted outright when removed (00008), and their tokens with them, by
-- the foreign key's cascade, as their credentials and sessions are.

ALTER TABLE public.households
    ADD COLUMN agent_access_enabled boolean NOT NULL DEFAULT true,
    ADD COLUMN agent_disabled_tools text[] NOT NULL DEFAULT '{}'
        CONSTRAINT households_agent_disabled_tools_size CHECK (cardinality(agent_disabled_tools) <= 200);

CREATE TABLE public.agent_tokens (
    id           uuid PRIMARY KEY,
    household_id uuid NOT NULL,
    member_id    uuid NOT NULL,
    -- The SHA-256 of the token's random part.
    token_hash   bytea NOT NULL CHECK (octet_length(token_hash) = 32),
    -- Cleaned by the server like a room name; 1 to 60 characters.
    name         text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 60),
    access       text NOT NULL CHECK (access IN ('read', 'read_write')),
    -- The tools the token was given when it was created, by name. It never
    -- gains one: a tool added to the app later is not here.
    tools        text[] NOT NULL CHECK (cardinality(tools) BETWEEN 1 AND 200),
    created_at   timestamptz NOT NULL CHECK (isfinite(created_at)),
    -- Set by the server from the lifetime the member chose; never moved.
    expires_at   timestamptz NOT NULL CHECK (isfinite(expires_at)),
    -- When an agent last used it, written at most about once an hour.
    last_used_at timestamptz CHECK (isfinite(last_used_at)),
    revoked_at   timestamptz CHECK (isfinite(revoked_at)),
    -- The member who revoked it (today always its own member).
    revoked_by   uuid,
    CONSTRAINT agent_tokens_token_hash_key UNIQUE (token_hash),
    CONSTRAINT agent_tokens_expiry_after_creation CHECK (expires_at > created_at),
    CONSTRAINT agent_tokens_revoked_shape CHECK (revoked_at IS NOT NULL OR revoked_by IS NULL),
    -- The member names the household with the row, as every reference here,
    -- so a token can never pair a member with another household. Removing
    -- the member removes their tokens (members are deleted outright today).
    CONSTRAINT agent_tokens_member_fkey FOREIGN KEY (household_id, member_id)
        REFERENCES public.members (household_id, id) ON DELETE CASCADE,
    CONSTRAINT agent_tokens_revoked_by_fkey FOREIGN KEY (household_id, revoked_by)
        REFERENCES public.members (household_id, id) ON DELETE SET NULL (revoked_by)
);

-- The member's list, newest first, and the count of their active tokens.
CREATE INDEX agent_tokens_member_idx ON public.agent_tokens (household_id, member_id, created_at DESC);
-- For the revoked_by reference's action when a member is removed.
CREATE INDEX agent_tokens_revoked_by_idx ON public.agent_tokens (household_id, revoked_by) WHERE revoked_by IS NOT NULL;

ALTER TABLE public.agent_tokens ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;

CREATE POLICY agent_tokens_tenant ON public.agent_tokens
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid)
    WITH CHECK (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);

-- The agent endpoint's lookup: in an identity transaction only, the one
-- token whose hash is presented.
CREATE POLICY agent_tokens_presented_read ON public.agent_tokens FOR SELECT
    USING (
        NULLIF(current_setting('app.household_id', true), '') IS NULL
        AND token_hash = decode(NULLIF(current_setting('app.agent_token_hash', true), ''), 'hex')
    );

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
    -- The owner changes the household's limits.
    EXECUTE pg_catalog.format('GRANT UPDATE (agent_access_enabled, agent_disabled_tools) ON public.households TO %I', app);
    -- A token is created, read, listed, marked used and revoked; never
    -- deleted (a member's removal cascades as the table's owner).
    EXECUTE pg_catalog.format('GRANT SELECT (id, household_id, member_id, token_hash, name, access, tools, created_at, expires_at, last_used_at, revoked_at, revoked_by) ON public.agent_tokens TO %I', app);
    EXECUTE pg_catalog.format('GRANT INSERT (id, household_id, member_id, token_hash, name, access, tools, created_at, expires_at) ON public.agent_tokens TO %I', app);
    EXECUTE pg_catalog.format('GRANT UPDATE (last_used_at, revoked_at, revoked_by) ON public.agent_tokens TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- Takes back the rights, then drops the table (with its policies and
-- indexes) and the columns. The tokens and the limits are lost: going down
-- below this migration switches agent access off for good.
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE ALL ON public.agent_tokens FROM %I', app);
        EXECUTE pg_catalog.format('REVOKE UPDATE (agent_access_enabled, agent_disabled_tools) ON public.households FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

DROP TABLE public.agent_tokens;
ALTER TABLE public.households
    DROP COLUMN agent_disabled_tools,
    DROP COLUMN agent_access_enabled;
