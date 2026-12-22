-- +goose Up
-- Sending an invite again (docs/product.md, "Sending again and withdrawing";
-- docs/tenancy.md, "Members and invites"). The link already sent keeps
-- working until the mail server accepts the email that carries the new one,
-- so an invite can hold two links for a moment: the one in use, and the one
-- whose email is on its way.
--
-- The pending link lives in three columns beside the live ones: its token's
-- hash, when it was handed to delivery and when it stops working. All three
-- are set together or none is. Once the mail server accepts the email, the
-- pending link takes the place of the live one in one statement; when it
-- does not, the pending link is cleared and the live one was never touched.
-- Whichever of the two links is presented first uses the invite up (the
-- invite is deleted by the claim), so the two can never both be accepted.
--
-- Two things that look a link up learn about the pending one: the join
-- screen's lookup (the policy that shows the one row whose hash is
-- presented, in a transaction with no household) and claim_invite, which
-- checks expiry with the database clock against the link that matched. Both
-- keep their shape: one row, found by a hash presented, nothing listed.
SET LOCAL search_path = pg_catalog, pg_temp;

ALTER TABLE public.invites
    ADD COLUMN next_token_hash bytea,
    ADD COLUMN next_sent_at    timestamptz,
    ADD COLUMN next_expires_at timestamptz,
    ADD CONSTRAINT invites_next_hash_length CHECK (octet_length(next_token_hash) = 32),
    ADD CONSTRAINT invites_next_shape CHECK (
        (next_token_hash IS NULL) = (next_sent_at IS NULL)
        AND (next_token_hash IS NULL) = (next_expires_at IS NULL)
    ),
    ADD CONSTRAINT invites_next_expiry_after_send CHECK (next_expires_at > next_sent_at),
    ADD CONSTRAINT invites_next_sent_after_create CHECK (next_sent_at >= created_at),
    ADD CONSTRAINT invites_next_differs CHECK (next_token_hash <> token_hash),
    ADD CONSTRAINT invites_next_token_hash_key UNIQUE (next_token_hash);

DROP POLICY invites_presented_read ON public.invites;
CREATE POLICY invites_presented_read ON public.invites FOR SELECT
    USING (
        NULLIF(current_setting('app.household_id', true), '') IS NULL
        AND (
            token_hash = decode(NULLIF(current_setting('app.invite_token_hash', true), ''), 'hex')
            OR next_token_hash = decode(NULLIF(current_setting('app.invite_token_hash', true), ''), 'hex')
        )
    );

-- Lock the matching live row before sampling time. The proof is the decoded
-- link token; it matches the live link or the pending one, and the expiry
-- checked is that of the one that matched.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION public.claim_invite(p_household uuid, p_id uuid, p_proof bytea) RETURNS boolean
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
    SELECT CASE WHEN token_hash = sha256(p_proof) THEN expires_at ELSE next_expires_at END INTO expiry
    FROM public.invites
    WHERE household_id = p_household AND id = p_id AND deleted_at IS NULL
        AND (token_hash = sha256(p_proof) OR next_token_hash = sha256(p_proof))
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
    IF app IS NULL OR app = '' OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        RAISE EXCEPTION 'the application role does not exist: create it before migrating'
            USING ERRCODE = 'undefined_object';
    END IF;
    IF app = CURRENT_USER THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    -- The pending link is read and written by the household's transaction:
    -- set when the owner sends the invite again, promoted or cleared when
    -- the email's fate is known.
    EXECUTE pg_catalog.format('GRANT SELECT (next_token_hash, next_sent_at, next_expires_at) ON public.invites TO %I', app);
    EXECUTE pg_catalog.format('GRANT UPDATE (next_token_hash, next_sent_at, next_expires_at) ON public.invites TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- Takes back the rights, restores the lookups as 00008 and 00013 wrote them
-- and drops the pending link. An invite that was waiting for an email to be
-- accepted keeps the link it had.
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE SELECT (next_token_hash, next_sent_at, next_expires_at) ON public.invites FROM %I', app);
        EXECUTE pg_catalog.format('REVOKE UPDATE (next_token_hash, next_sent_at, next_expires_at) ON public.invites FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

DROP POLICY invites_presented_read ON public.invites;
CREATE POLICY invites_presented_read ON public.invites FOR SELECT
    USING (
        NULLIF(current_setting('app.household_id', true), '') IS NULL
        AND token_hash = decode(NULLIF(current_setting('app.invite_token_hash', true), ''), 'hex')
    );

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION public.claim_invite(p_household uuid, p_id uuid, p_proof bytea) RETURNS boolean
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

ALTER TABLE public.invites
    DROP CONSTRAINT invites_next_token_hash_key,
    DROP CONSTRAINT invites_next_differs,
    DROP CONSTRAINT invites_next_sent_after_create,
    DROP CONSTRAINT invites_next_expiry_after_send,
    DROP CONSTRAINT invites_next_shape,
    DROP CONSTRAINT invites_next_hash_length,
    DROP COLUMN next_expires_at,
    DROP COLUMN next_sent_at,
    DROP COLUMN next_token_hash;

SET LOCAL search_path TO DEFAULT;
