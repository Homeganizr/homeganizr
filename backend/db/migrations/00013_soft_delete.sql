-- +goose Up
SET LOCAL search_path = pg_catalog, pg_temp;

ALTER TABLE public.members
    ADD COLUMN deleted_at timestamptz,
    ADD COLUMN deleted_by uuid,
    ADD CONSTRAINT members_deletion_shape CHECK (
        (deleted_at IS NULL) = (deleted_by IS NULL) AND (NOT owner OR deleted_at IS NULL)
    ),
    ADD CONSTRAINT members_deleted_by_fkey FOREIGN KEY (household_id, deleted_by)
        REFERENCES public.members (household_id, id),
    DROP CONSTRAINT members_household_colour_key;
CREATE UNIQUE INDEX members_household_colour_key ON public.members (household_id, colour) WHERE deleted_at IS NULL;

ALTER TABLE public.rooms
    ADD COLUMN deleted_at timestamptz,
    ADD COLUMN deleted_by uuid,
    ADD CONSTRAINT rooms_deletion_shape CHECK ((deleted_at IS NULL) = (deleted_by IS NULL)),
    ADD CONSTRAINT rooms_deleted_by_fkey FOREIGN KEY (household_id, deleted_by)
        REFERENCES public.members (household_id, id),
    DROP CONSTRAINT rooms_household_position_key;
-- Keep reorder's deferred uniqueness. NULL positions in this key leave
-- removed rooms out while keeping their old positions in the stored rows.
ALTER TABLE public.rooms
    ADD COLUMN live_position integer GENERATED ALWAYS AS (CASE WHEN deleted_at IS NULL THEN position END) STORED,
    ADD CONSTRAINT rooms_household_position_key UNIQUE (household_id, live_position) DEFERRABLE INITIALLY DEFERRED;
DROP INDEX public.rooms_household_name_key;
CREATE UNIQUE INDEX rooms_household_name_key ON public.rooms (household_id, name_key) WHERE deleted_at IS NULL;

ALTER TABLE public.invites
    ADD COLUMN deleted_at timestamptz,
    ADD COLUMN deleted_by uuid,
    ADD CONSTRAINT invites_deletion_shape CHECK ((deleted_at IS NULL) = (deleted_by IS NULL)),
    ADD CONSTRAINT invites_deleted_by_fkey FOREIGN KEY (household_id, deleted_by)
        REFERENCES public.members (household_id, id),
    DROP CONSTRAINT invites_household_email_key;
CREATE UNIQUE INDEX invites_household_email_key ON public.invites (household_id, email) WHERE deleted_at IS NULL;
-- The hash of a withdrawn link stays reserved, like the row ID: it must
-- never be issued to a different invite.

-- Keep the former member's email for audit. Retirement clears the password
-- verifier and removes the email from the deployment-wide live key.
ALTER TABLE public.credentials
    ADD COLUMN retired_at timestamptz,
    ALTER COLUMN password_hash DROP NOT NULL,
    ADD CONSTRAINT credentials_retirement_shape CHECK ((retired_at IS NULL) = (password_hash IS NOT NULL)),
    DROP CONSTRAINT credentials_email_key;
CREATE UNIQUE INDEX credentials_email_key ON public.credentials (email) WHERE retired_at IS NULL;
ALTER TABLE public.agent_tokens ADD COLUMN owner_removed boolean NOT NULL DEFAULT false;

-- The application can use only live rows, even in a presented identity
-- transaction. These restrictions apply in addition to the existing tenant
-- and presented-identity policies. The table owner, used by the removal
-- functions, remains scoped by the original household policies.
-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    EXECUTE pg_catalog.format('CREATE POLICY members_live ON public.members AS RESTRICTIVE TO %I USING (deleted_at IS NULL)', app);
    EXECUTE pg_catalog.format('CREATE POLICY rooms_live ON public.rooms AS RESTRICTIVE TO %I USING (deleted_at IS NULL)', app);
    EXECUTE pg_catalog.format('CREATE POLICY invites_live ON public.invites AS RESTRICTIVE TO %I USING (deleted_at IS NULL)', app);
    EXECUTE pg_catalog.format('CREATE POLICY credentials_live ON public.credentials AS RESTRICTIVE TO %I USING (retired_at IS NULL)', app);
    EXECUTE pg_catalog.format('CREATE POLICY agent_tokens_live_owner ON public.agent_tokens AS RESTRICTIVE TO %I USING (NOT owner_removed)', app);
    EXECUTE pg_catalog.format('REVOKE INSERT, DELETE ON public.members, public.rooms FROM %I', app);
    EXECUTE pg_catalog.format('REVOKE DELETE ON public.invites FROM %I', app);
    EXECUTE pg_catalog.format('GRANT INSERT (id, household_id, name, colour, language, owner, created_at, updated_at, time_format) ON public.members TO %I', app);
    EXECUTE pg_catalog.format('GRANT INSERT (id, household_id, name, name_key, position, created_at, updated_at) ON public.rooms TO %I', app);
    EXECUTE pg_catalog.format('GRANT SELECT (deleted_at) ON public.invites TO %I', app);
END
$$;
-- +goose StatementEnd

-- The normal FKs enforce household and identifier integrity. For new
-- operational references, also lock and check the target is still live.
-- The removal functions take FOR UPDATE so a competing reference either
-- finishes before the cleanup or waits and fails the live check.
-- +goose StatementBegin
CREATE FUNCTION public.require_live_reference() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    column_name text := TG_ARGV[0];
    target_id uuid;
BEGIN
    CASE column_name
        WHEN 'assignee_id' THEN target_id := NEW.assignee_id;
        WHEN 'room_id' THEN target_id := NEW.room_id;
        WHEN 'deleted_by' THEN target_id := NEW.deleted_by;
        WHEN 'acted_by' THEN target_id := NEW.acted_by;
        WHEN 'member_id' THEN target_id := NEW.member_id;
        WHEN 'revoked_by' THEN target_id := NEW.revoked_by;
    END CASE;
    IF target_id IS NULL THEN
        RETURN NEW;
    END IF;
    IF column_name = 'room_id' THEN
        PERFORM 1 FROM public.rooms
        WHERE household_id = NEW.household_id AND id = target_id AND deleted_at IS NULL FOR KEY SHARE;
    ELSE
        PERFORM 1 FROM public.members
        WHERE household_id = NEW.household_id AND id = target_id AND deleted_at IS NULL FOR KEY SHARE;
    END IF;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'reference requires a live target'
            USING ERRCODE = 'foreign_key_violation', TABLE = TG_TABLE_NAME, CONSTRAINT = TG_ARGV[1];
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd

CREATE TRIGGER tasks_live_assignee AFTER INSERT OR UPDATE OF assignee_id, household_id ON public.tasks
    FOR EACH ROW EXECUTE FUNCTION public.require_live_reference('assignee_id', 'tasks_assignee_fkey');
CREATE TRIGGER tasks_live_room AFTER INSERT OR UPDATE OF room_id, household_id ON public.tasks
    FOR EACH ROW EXECUTE FUNCTION public.require_live_reference('room_id', 'tasks_room_fkey');
CREATE TRIGGER tasks_live_deleter AFTER INSERT OR UPDATE OF deleted_by, household_id ON public.tasks
    FOR EACH ROW EXECUTE FUNCTION public.require_live_reference('deleted_by', 'tasks_deleted_by_fkey');
CREATE TRIGGER occurrences_live_actor AFTER INSERT OR UPDATE OF acted_by, household_id ON public.occurrences
    FOR EACH ROW EXECUTE FUNCTION public.require_live_reference('acted_by', 'occurrences_acted_by_fkey');
CREATE TRIGGER credentials_live_member AFTER INSERT OR UPDATE OF member_id, household_id ON public.credentials
    FOR EACH ROW EXECUTE FUNCTION public.require_live_reference('member_id', 'credentials_member_fkey');
CREATE TRIGGER sessions_live_member AFTER INSERT OR UPDATE OF member_id, household_id ON public.sessions
    FOR EACH ROW EXECUTE FUNCTION public.require_live_reference('member_id', 'sessions_member_fkey');
CREATE TRIGGER agent_tokens_live_member AFTER INSERT OR UPDATE OF member_id, household_id ON public.agent_tokens
    FOR EACH ROW EXECUTE FUNCTION public.require_live_reference('member_id', 'agent_tokens_member_fkey');
CREATE TRIGGER agent_tokens_live_revoker AFTER INSERT OR UPDATE OF revoked_by, household_id ON public.agent_tokens
    FOR EACH ROW EXECUTE FUNCTION public.require_live_reference('revoked_by', 'agent_tokens_revoked_by_fkey');
REVOKE ALL ON FUNCTION public.require_live_reference() FROM PUBLIC;

-- Only these entry points can mark rows through the application role.
-- They validate the household and the actor before any privileged write.
-- The application takes the same advisory locks as the old removal paths.
-- +goose StatementBegin
CREATE FUNCTION public.remove_member(p_household uuid, p_id uuid, p_actor uuid, p_at timestamptz) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF p_household IS DISTINCT FROM NULLIF(current_setting('app.household_id', true), '')::uuid THEN
        RETURN false;
    END IF;
    PERFORM 1 FROM public.members
    WHERE household_id = p_household AND id = p_actor AND owner AND deleted_at IS NULL FOR KEY SHARE;
    IF NOT FOUND THEN
        RETURN false;
    END IF;

    -- Completion and discard take the task row before their actor. Hold
    -- affected tasks, including deleted tasks, before locking the member.
    PERFORM id FROM public.tasks
    WHERE household_id = p_household AND (assignee_id = p_id OR deleted_by = p_id)
    ORDER BY id FOR UPDATE;
    PERFORM 1 FROM public.members
    WHERE household_id = p_household AND id = p_id AND NOT owner AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN false;
    END IF;

    UPDATE public.tasks SET assignee_id = NULL WHERE household_id = p_household AND assignee_id = p_id;
    UPDATE public.tasks SET deleted_by = NULL WHERE household_id = p_household AND deleted_by = p_id;
    UPDATE public.occurrences SET acted_by = NULL WHERE household_id = p_household AND acted_by = p_id;
    UPDATE public.credentials SET retired_at = p_at, password_hash = NULL
    WHERE household_id = p_household AND member_id = p_id;
    DELETE FROM public.sessions WHERE household_id = p_household AND member_id = p_id;
    -- Preserve anonymization on any token the member had revoked. Retain
    -- their own tokens, ending all unrevoked ones and hiding their history.
    UPDATE public.agent_tokens SET revoked_by = NULL WHERE household_id = p_household AND revoked_by = p_id;
    UPDATE public.agent_tokens SET owner_removed = true, revoked_at = coalesce(revoked_at, p_at),
        revoked_by = CASE WHEN revoked_at IS NULL THEN p_actor ELSE revoked_by END
    WHERE household_id = p_household AND member_id = p_id;

    UPDATE public.members SET deleted_at = p_at, deleted_by = p_actor
    WHERE household_id = p_household AND id = p_id;
    RETURN true;
END
$$;

CREATE FUNCTION public.remove_room(p_household uuid, p_id uuid, p_actor uuid, p_at timestamptz) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF p_household IS DISTINCT FROM NULLIF(current_setting('app.household_id', true), '')::uuid THEN
        RETURN false;
    END IF;
    PERFORM 1 FROM public.members
    WHERE household_id = p_household AND id = p_actor AND deleted_at IS NULL FOR KEY SHARE;
    IF NOT FOUND THEN
        RETURN false;
    END IF;
    PERFORM id FROM public.tasks WHERE household_id = p_household AND room_id = p_id ORDER BY id FOR UPDATE;
    PERFORM 1 FROM public.rooms
    WHERE household_id = p_household AND id = p_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN false;
    END IF;
    UPDATE public.tasks SET room_id = NULL WHERE household_id = p_household AND room_id = p_id;
    UPDATE public.rooms SET deleted_at = p_at, deleted_by = p_actor
    WHERE household_id = p_household AND id = p_id;
    RETURN true;
END
$$;

CREATE FUNCTION public.withdraw_invite(p_household uuid, p_id uuid, p_actor uuid, p_at timestamptz) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF p_household IS DISTINCT FROM NULLIF(current_setting('app.household_id', true), '')::uuid THEN
        RETURN false;
    END IF;
    PERFORM 1 FROM public.members
    WHERE household_id = p_household AND id = p_actor AND owner AND deleted_at IS NULL FOR KEY SHARE;
    IF NOT FOUND THEN
        RETURN false;
    END IF;
    UPDATE public.invites SET deleted_at = p_at, deleted_by = p_actor
    WHERE household_id = p_household AND id = p_id AND deleted_at IS NULL;
    RETURN FOUND;
END
$$;

-- Lock the matching live row before sampling time. The proof is the decoded
-- link token; storing only its digest keeps a read of the row from granting
-- the power to redeem it.
CREATE FUNCTION public.claim_invite(p_household uuid, p_id uuid, p_proof bytea) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    expiry timestamptz;
BEGIN
    IF p_household IS DISTINCT FROM NULLIF(current_setting('app.household_id', true), '')::uuid
        OR octet_length(p_proof) IS DISTINCT FROM 32 THEN
        RETURN false;
    END IF;
    SELECT expires_at INTO expiry FROM public.invites
    WHERE household_id = p_household AND id = p_id AND deleted_at IS NULL
        AND token_hash = sha256(p_proof)
    FOR UPDATE;
    IF NOT FOUND OR expiry <= clock_timestamp() THEN
        RETURN false;
    END IF;
    DELETE FROM public.invites WHERE household_id = p_household AND id = p_id;
    RETURN FOUND;
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    REVOKE ALL ON FUNCTION public.remove_member(uuid, uuid, uuid, timestamptz),
        public.remove_room(uuid, uuid, uuid, timestamptz), public.withdraw_invite(uuid, uuid, uuid, timestamptz),
        public.claim_invite(uuid, uuid, bytea) FROM PUBLIC;
    EXECUTE pg_catalog.format('GRANT EXECUTE ON FUNCTION public.remove_member(uuid, uuid, uuid, timestamptz), '
        'public.remove_room(uuid, uuid, uuid, timestamptz), public.withdraw_invite(uuid, uuid, uuid, timestamptz), '
        'public.claim_invite(uuid, uuid, bytea) TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
SET LOCAL search_path = pg_catalog, pg_temp;

-- The old schema cannot represent these rows. In particular the old app
-- can physically delete a live member who is the actor of a retained
-- removal, so a detached archive alone cannot preserve the audit FKs.
-- Each NO FORCE also excludes concurrent writers until down commits.
ALTER TABLE public.invites NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.rooms NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.members NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.credentials NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.agent_tokens NO FORCE ROW LEVEL SECURITY;
-- +goose StatementBegin
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.invites WHERE deleted_at IS NOT NULL)
        OR EXISTS (SELECT 1 FROM public.rooms WHERE deleted_at IS NOT NULL)
        OR EXISTS (SELECT 1 FROM public.members WHERE deleted_at IS NOT NULL)
        OR EXISTS (SELECT 1 FROM public.credentials WHERE retired_at IS NOT NULL)
        OR EXISTS (SELECT 1 FROM public.agent_tokens WHERE owner_removed)
    THEN
        RAISE EXCEPTION 'soft-delete rollback would lose retained data'
            USING ERRCODE = 'object_not_in_prerequisite_state';
    END IF;
END
$$;
-- +goose StatementEnd
ALTER TABLE public.invites FORCE ROW LEVEL SECURITY;
ALTER TABLE public.rooms FORCE ROW LEVEL SECURITY;
ALTER TABLE public.members FORCE ROW LEVEL SECURITY;
ALTER TABLE public.credentials FORCE ROW LEVEL SECURITY;
ALTER TABLE public.agent_tokens FORCE ROW LEVEL SECURITY;

DROP FUNCTION public.remove_member(uuid, uuid, uuid, timestamptz),
    public.remove_room(uuid, uuid, uuid, timestamptz), public.withdraw_invite(uuid, uuid, uuid, timestamptz),
    public.claim_invite(uuid, uuid, bytea);
DROP TRIGGER tasks_live_assignee ON public.tasks;
DROP TRIGGER tasks_live_room ON public.tasks;
DROP TRIGGER tasks_live_deleter ON public.tasks;
DROP TRIGGER occurrences_live_actor ON public.occurrences;
DROP TRIGGER credentials_live_member ON public.credentials;
DROP TRIGGER sessions_live_member ON public.sessions;
DROP TRIGGER agent_tokens_live_member ON public.agent_tokens;
DROP TRIGGER agent_tokens_live_revoker ON public.agent_tokens;
DROP FUNCTION public.require_live_reference();

DROP POLICY agent_tokens_live_owner ON public.agent_tokens;
DROP POLICY credentials_live ON public.credentials;
DROP POLICY invites_live ON public.invites;
DROP POLICY rooms_live ON public.rooms;
DROP POLICY members_live ON public.members;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    EXECUTE pg_catalog.format('REVOKE INSERT (id, household_id, name, colour, language, owner, created_at, updated_at, time_format) ON public.members FROM %I', app);
    EXECUTE pg_catalog.format('REVOKE INSERT (id, household_id, name, name_key, position, created_at, updated_at) ON public.rooms FROM %I', app);
    EXECUTE pg_catalog.format('GRANT INSERT, DELETE ON public.members, public.rooms TO %I', app);
    EXECUTE pg_catalog.format('REVOKE SELECT (deleted_at) ON public.invites FROM %I', app);
    EXECUTE pg_catalog.format('GRANT DELETE ON public.invites TO %I', app);
END
$$;
-- +goose StatementEnd

ALTER TABLE public.agent_tokens DROP COLUMN owner_removed;
ALTER TABLE public.credentials
    DROP CONSTRAINT credentials_retirement_shape,
    DROP COLUMN retired_at,
    ALTER COLUMN password_hash SET NOT NULL;
ALTER TABLE public.credentials ADD CONSTRAINT credentials_email_key UNIQUE (email);
ALTER TABLE public.invites DROP COLUMN deleted_at, DROP COLUMN deleted_by;
ALTER TABLE public.invites ADD CONSTRAINT invites_household_email_key UNIQUE (household_id, email);
ALTER TABLE public.rooms DROP COLUMN live_position, DROP COLUMN deleted_at, DROP COLUMN deleted_by;
ALTER TABLE public.rooms ADD CONSTRAINT rooms_household_position_key UNIQUE (household_id, position) DEFERRABLE INITIALLY DEFERRED;
CREATE UNIQUE INDEX rooms_household_name_key ON public.rooms (household_id, name_key);
ALTER TABLE public.members DROP COLUMN deleted_at, DROP COLUMN deleted_by;
ALTER TABLE public.members ADD CONSTRAINT members_household_colour_key UNIQUE (household_id, colour);

SET LOCAL search_path TO DEFAULT;
