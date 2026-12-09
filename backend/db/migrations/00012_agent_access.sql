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
-- the foreign key's cascade, as their credentials and sessions are. A
-- trigger makes the mark final: once revoked_at is set, no role can clear or
-- move it, nor change who revoked it.
--
-- A list of tool names (the household's switched-off tools, a token's tools)
-- is one-dimensional, holds no NULL, and every name is a tool name as the
-- contract spells one (AgentToolName: a lowercase letter, then up to 63
-- lowercase letters, digits or underscores). Joined with commas, the whole
-- list must match that pattern, which checks every element at once; and
-- split again at the commas it must give as many names as it holds, so no
-- element hides a comma.

ALTER TABLE public.households
    ADD COLUMN agent_access_enabled boolean NOT NULL DEFAULT true,
    ADD COLUMN agent_disabled_tools text[] NOT NULL DEFAULT '{}'
        CONSTRAINT households_agent_disabled_tools_size CHECK (cardinality(agent_disabled_tools) <= 200)
        CONSTRAINT households_agent_disabled_tools_names CHECK (
            cardinality(agent_disabled_tools) = 0
            OR (array_ndims(agent_disabled_tools) = 1
                AND array_position(agent_disabled_tools, NULL) IS NULL
                AND array_to_string(agent_disabled_tools, ',') ~ '^[a-z][a-z0-9_]{0,63}(,[a-z][a-z0-9_]{0,63})*$'
                AND cardinality(string_to_array(array_to_string(agent_disabled_tools, ','), ',')) = cardinality(agent_disabled_tools))
        ),
    -- Grows with every change to the two settings above and never goes back,
    -- so a screen can tell an older answer from a newer one.
    ADD COLUMN agent_settings_version bigint NOT NULL DEFAULT 0
        CONSTRAINT households_agent_settings_version_nonnegative CHECK (agent_settings_version >= 0);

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
    tools        text[] NOT NULL
        CONSTRAINT agent_tokens_tools_names CHECK (
            cardinality(tools) BETWEEN 1 AND 200
            AND array_ndims(tools) = 1
            AND array_position(tools, NULL) IS NULL
            AND array_to_string(tools, ',') ~ '^[a-z][a-z0-9_]{0,63}(,[a-z][a-z0-9_]{0,63})*$'
            AND cardinality(string_to_array(array_to_string(tools, ','), ',')) = cardinality(tools)
        ),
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
    -- The longest lifetime a member can choose is 365 days.
    CONSTRAINT agent_tokens_lifetime_bounded CHECK (expires_at - created_at <= interval '365 days'),
    CONSTRAINT agent_tokens_revoked_shape CHECK (revoked_at IS NOT NULL OR revoked_by IS NULL),
    -- The member names the household with the row, as every reference here,
    -- so a token can never pair a member with another household. Removing
    -- the member removes their tokens (members are deleted outright today).
    CONSTRAINT agent_tokens_member_fkey FOREIGN KEY (household_id, member_id)
        REFERENCES public.members (household_id, id) ON DELETE CASCADE,
    CONSTRAINT agent_tokens_revoked_by_fkey FOREIGN KEY (household_id, revoked_by)
        REFERENCES public.members (household_id, id) ON DELETE SET NULL (revoked_by)
);

-- The count of the tokens a member created lately.
CREATE INDEX agent_tokens_member_idx ON public.agent_tokens (household_id, member_id, created_at DESC);
-- The member's list and the count of their active tokens, by when a token
-- stops or stopped working: its revocation if earlier, otherwise its expiry
-- (least ignores a NULL revoked_at). A member's old history is not read.
CREATE INDEX agent_tokens_member_ended_idx ON public.agent_tokens (household_id, member_id, (least(revoked_at, expires_at)));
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

-- A revocation is final. The application role may set revoked_at and
-- revoked_by once, together; the trigger refuses any later change to either,
-- from any role, so a revoked token can never work again and the record of
-- who revoked it cannot be rewritten. The one change allowed afterwards is
-- revoked_by becoming NULL, the foreign key's action when the member who
-- revoked is removed.
-- +goose StatementBegin
CREATE FUNCTION public.agent_tokens_revocation_is_final() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF OLD.revoked_at IS NOT NULL AND NEW.revoked_at IS DISTINCT FROM OLD.revoked_at THEN
        RAISE EXCEPTION 'a revoked agent token stays revoked'
            USING ERRCODE = 'check_violation', TABLE = 'agent_tokens', COLUMN = 'revoked_at';
    END IF;
    IF OLD.revoked_at IS NOT NULL AND NEW.revoked_by IS NOT NULL AND NEW.revoked_by IS DISTINCT FROM OLD.revoked_by THEN
        RAISE EXCEPTION 'who revoked an agent token is not rewritten'
            USING ERRCODE = 'check_violation', TABLE = 'agent_tokens', COLUMN = 'revoked_by';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd

CREATE TRIGGER agent_tokens_revocation_is_final
    BEFORE UPDATE OF revoked_at, revoked_by ON public.agent_tokens
    FOR EACH ROW EXECUTE FUNCTION public.agent_tokens_revocation_is_final();

REVOKE ALL ON FUNCTION public.agent_tokens_revocation_is_final() FROM PUBLIC;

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
    EXECUTE pg_catalog.format('GRANT UPDATE (agent_access_enabled, agent_disabled_tools, agent_settings_version) ON public.households TO %I', app);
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
-- Takes back the rights, then drops the table (with its policies, indexes and
-- trigger), the trigger's function and the columns. The tokens and the limits are lost: going down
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
        -- Absent from a database that applied an earlier draft of this
        -- unreleased migration.
        IF EXISTS (SELECT 1 FROM pg_catalog.pg_attribute
                   WHERE attrelid = 'public.households'::pg_catalog.regclass AND attname = 'agent_settings_version' AND NOT attisdropped) THEN
            EXECUTE pg_catalog.format('REVOKE UPDATE (agent_settings_version) ON public.households FROM %I', app);
        END IF;
    END IF;
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

DROP TABLE public.agent_tokens;
-- IF EXISTS: a database that applied an earlier draft of this unreleased
-- migration, without the trigger or the version, can still go down.
DROP FUNCTION IF EXISTS public.agent_tokens_revocation_is_final();
ALTER TABLE public.households
    DROP COLUMN IF EXISTS agent_settings_version,
    DROP COLUMN agent_disabled_tools,
    DROP COLUMN agent_access_enabled;
