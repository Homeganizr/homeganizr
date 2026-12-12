-- +goose Up
-- Password reset links (docs/product.md, "Forgotten password"). A row is one
-- link that was handed to the mail server for a member: only the SHA-256 of
-- the link's random token is stored, with the member it opens and when it
-- stops working. It is deleted when it is used, when a newer link for the
-- same member has been accepted by the mail server, when its email could not
-- be sent, when the member is removed, and by the sweep once it has expired.
--
-- Row-level security, enabled and forced. No household transaction sees a
-- row: nothing lists links, not even a household's own. The application role
-- reaches a row only in an identity transaction (no household set) that
-- presents the link's token hash in app.password_reset_token_hash:
--   - to create it, and only for the member whose live credential has the
--     email the transaction presents in app.sign_in_email;
--   - to read it, before the redemption;
--   - to delete it, when its email could not be sent.
-- Everything else goes through functions that run as the table's owner and
-- check the household the transaction is scoped to: the redemption (which
-- also writes the new password verifier and ends the member's sessions),
-- retiring a member's earlier links, the sweep, and a member's removal.
--
-- Whether a link has run out is decided by the database's clock, which also
-- set expires_at.

SET LOCAL search_path = pg_catalog, pg_temp;

CREATE TABLE public.password_resets (
    token_hash   bytea PRIMARY KEY CHECK (octet_length(token_hash) = 32),
    member_id    uuid NOT NULL,
    household_id uuid NOT NULL,
    created_at   timestamptz NOT NULL DEFAULT statement_timestamp(),
    expires_at   timestamptz NOT NULL,
    CONSTRAINT password_resets_expiry_after_creation CHECK (expires_at > created_at),
    CONSTRAINT password_resets_member_fkey FOREIGN KEY (household_id, member_id)
        REFERENCES public.members (household_id, id) ON DELETE CASCADE
);

CREATE INDEX password_resets_member_idx ON public.password_resets (household_id, member_id);
CREATE INDEX password_resets_expiry_idx ON public.password_resets (expires_at);

ALTER TABLE public.password_resets ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;

-- The mail worker creates the link of the member whose live credential has
-- the presented email, in an identity transaction presenting the link's
-- hash. The credential is read under its own policies: the presented email
-- only (credentials_sign_in), and never a retired one (credentials_live).
CREATE POLICY password_resets_issue ON public.password_resets FOR INSERT
    WITH CHECK (
        NULLIF(current_setting('app.household_id', true), '') IS NULL
        AND token_hash = decode(NULLIF(current_setting('app.password_reset_token_hash', true), ''), 'hex')
        AND EXISTS (
            SELECT 1 FROM public.credentials c
            WHERE c.email = NULLIF(current_setting('app.sign_in_email', true), '')
              AND c.member_id = password_resets.member_id
              AND c.household_id = password_resets.household_id
        )
    );

-- The one link whose hash is presented, in an identity transaction only.
-- DELETE also uses this policy when its query names columns.
CREATE POLICY password_resets_presented_read ON public.password_resets FOR SELECT
    USING (
        NULLIF(current_setting('app.household_id', true), '') IS NULL
        AND token_hash = decode(NULLIF(current_setting('app.password_reset_token_hash', true), ''), 'hex')
    );

-- A link whose email could not be sent is deleted by the worker.
CREATE POLICY password_resets_presented_discard ON public.password_resets FOR DELETE
    USING (
        NULLIF(current_setting('app.household_id', true), '') IS NULL
        AND token_hash = decode(NULLIF(current_setting('app.password_reset_token_hash', true), ''), 'hex')
    );

-- The functions below run as the owner (this role), which forced row-level
-- security also binds: it reads and deletes the links of the household the
-- transaction is scoped to, and nothing else; the sweep, expired links only.
CREATE POLICY password_resets_owner_read ON public.password_resets FOR SELECT TO CURRENT_USER
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);
CREATE POLICY password_resets_owner_delete ON public.password_resets FOR DELETE TO CURRENT_USER
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);
CREATE POLICY password_resets_sweep_read ON public.password_resets FOR SELECT
    TO CURRENT_USER USING (expires_at <= statement_timestamp());
CREATE POLICY password_resets_sweep_lock ON public.password_resets FOR UPDATE
    TO CURRENT_USER USING (expires_at <= statement_timestamp()) WITH CHECK (false);
CREATE POLICY password_resets_sweep_delete ON public.password_resets FOR DELETE
    TO CURRENT_USER USING (expires_at <= statement_timestamp());

-- +goose StatementBegin
-- Uses the link p_token_hash of member p_member: in the household the
-- transaction is scoped to, it deletes every link of the member (the one
-- used included), writes the new password verifier and ends every session of
-- the member. False, with nothing changed that the caller keeps (it rolls
-- back on false), when the link is unknown, of another member, expired by the
-- database's clock, or when the member or their credential is no longer
-- live. The member's row is held first (FOR KEY SHARE), before the link's,
-- the order a removal locks in (the member, then their links), so a removal
-- racing a reset waits or is waited for, and never deadlocks with it. Access
-- tokens are left alone. The caller presents the hash, never the token.
CREATE FUNCTION public.reset_member_password(p_household uuid, p_member uuid, p_token_hash bytea, p_password_hash text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    expiry timestamptz;
BEGIN
    IF p_household IS DISTINCT FROM NULLIF(current_setting('app.household_id', true), '')::uuid
        OR octet_length(p_token_hash) IS DISTINCT FROM 32
        OR p_password_hash IS NULL OR p_password_hash NOT LIKE '$argon2id$%' THEN
        RETURN false;
    END IF;
    PERFORM 1 FROM public.members
    WHERE household_id = p_household AND id = p_member AND deleted_at IS NULL FOR KEY SHARE;
    IF NOT FOUND THEN
        RETURN false;
    END IF;
    DELETE FROM public.password_resets
    WHERE household_id = p_household AND member_id = p_member AND token_hash = p_token_hash
    RETURNING expires_at INTO expiry;
    IF NOT FOUND OR expiry <= clock_timestamp() THEN
        RETURN false;
    END IF;
    UPDATE public.credentials SET password_hash = p_password_hash, updated_at = statement_timestamp()
    WHERE household_id = p_household AND member_id = p_member AND retired_at IS NULL;
    IF NOT FOUND THEN
        RETURN false;
    END IF;
    DELETE FROM public.password_resets WHERE household_id = p_household AND member_id = p_member;
    DELETE FROM public.sessions WHERE household_id = p_household AND member_id = p_member;
    RETURN true;
END
$$;

-- Once the mail server has accepted the email of link p_token_hash, the
-- member's earlier links stop working: deletes every other link of the
-- member the link names, in the household the transaction is scoped to, and
-- says how many. Nothing when the link is gone (used meanwhile).
CREATE FUNCTION public.supersede_password_resets(p_household uuid, p_token_hash bytea) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    gone bigint;
BEGIN
    IF p_household IS DISTINCT FROM NULLIF(current_setting('app.household_id', true), '')::uuid THEN
        RETURN 0;
    END IF;
    DELETE FROM public.password_resets r
    WHERE r.household_id = p_household AND r.token_hash <> p_token_hash
      AND r.member_id = (SELECT k.member_id FROM public.password_resets k
                         WHERE k.household_id = p_household AND k.token_hash = p_token_hash);
    GET DIAGNOSTICS gone = ROW_COUNT;
    RETURN gone;
END
$$;

-- Deletes at most 1000 links that have expired by the database's clock,
-- passing over any a transaction holds, and says how many.
CREATE FUNCTION public.sweep_expired_password_resets() RETURNS bigint
    LANGUAGE sql
    SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
    WITH gone AS (
        DELETE FROM public.password_resets
        WHERE token_hash IN (
            SELECT token_hash FROM public.password_resets
            WHERE expires_at <= pg_catalog.statement_timestamp()
            ORDER BY expires_at
            LIMIT 1000
            FOR UPDATE SKIP LOCKED
        )
        RETURNING 1
    )
    SELECT pg_catalog.count(*) FROM gone
$$;

-- 00013's removal, which now also deletes the member's password reset
-- links, after their sessions: a removed member's link is gone, not only
-- refused.
CREATE OR REPLACE FUNCTION public.remove_member(p_household uuid, p_id uuid, p_actor uuid, p_at timestamptz) RETURNS boolean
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
    DELETE FROM public.password_resets WHERE household_id = p_household AND member_id = p_id;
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
-- +goose StatementEnd

REVOKE ALL ON FUNCTION public.reset_member_password(uuid, uuid, bytea, text),
    public.supersede_password_resets(uuid, bytea), public.sweep_expired_password_resets() FROM PUBLIC;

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
    -- A link is created, read before its redemption and deleted when its
    -- email failed; everything else goes through the functions.
    EXECUTE pg_catalog.format('GRANT SELECT (token_hash, member_id, household_id, expires_at) ON public.password_resets TO %I', app);
    EXECUTE pg_catalog.format('GRANT INSERT (token_hash, member_id, household_id, expires_at), DELETE ON public.password_resets TO %I', app);
    EXECUTE pg_catalog.format('GRANT EXECUTE ON FUNCTION public.reset_member_password(uuid, uuid, bytea, text), '
        'public.supersede_password_resets(uuid, bytea), public.sweep_expired_password_resets() TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE ALL ON public.password_resets FROM %I', app);
        EXECUTE pg_catalog.format('REVOKE ALL ON FUNCTION public.reset_member_password(uuid, uuid, bytea, text), '
            'public.supersede_password_resets(uuid, bytea), public.sweep_expired_password_resets() FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

-- 00013's removal, as it was.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION public.remove_member(p_household uuid, p_id uuid, p_actor uuid, p_at timestamptz) RETURNS boolean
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
-- +goose StatementEnd

DROP FUNCTION public.reset_member_password(uuid, uuid, bytea, text),
    public.supersede_password_resets(uuid, bytea), public.sweep_expired_password_resets();
DROP TABLE public.password_resets;

SET LOCAL search_path TO DEFAULT;
