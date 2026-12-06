-- +goose Up
SET LOCAL search_path = pg_catalog, pg_temp;

-- Each signup attempt stands alone. Only credentials enforce email uniqueness.
CREATE TABLE public.pending_household_confirmations (
    token_hash    bytea PRIMARY KEY CHECK (octet_length(token_hash) = 32),
    email         text NOT NULL CHECK (
        email <> '' AND char_length(email) <= 254
        AND email = lower(email COLLATE "C") AND email = btrim(email)
    ),
    name          text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
    password_hash text NOT NULL CHECK (password_hash LIKE '$argon2id$%'),
    language      text NOT NULL CHECK (language IN ('en', 'fr', 'es')),
    time_zone     text NOT NULL CHECK (time_zone <> '' AND char_length(time_zone) <= 64),
    created_at    timestamptz NOT NULL DEFAULT statement_timestamp(),
    expires_at    timestamptz NOT NULL DEFAULT (statement_timestamp() + interval '24 hours')
        CHECK (expires_at > created_at)
);

CREATE INDEX pending_household_confirmations_expiry_idx ON public.pending_household_confirmations (expires_at);

ALTER TABLE public.pending_household_confirmations ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;

CREATE POLICY pending_confirmations_insert ON public.pending_household_confirmations FOR INSERT
    WITH CHECK (
        NULLIF(current_setting('app.household_id', true), '') IS NULL
        AND email = NULLIF(current_setting('app.sign_in_email', true), '')
        AND token_hash = decode(NULLIF(current_setting('app.confirmation_token_hash', true), ''), 'hex')
    );

-- DELETE also uses the SELECT policy when its query names columns.
CREATE POLICY pending_confirmations_read ON public.pending_household_confirmations FOR SELECT
    USING (
        token_hash = decode(NULLIF(current_setting('app.confirmation_token_hash', true), ''), 'hex')
        AND expires_at > statement_timestamp()
    );

CREATE POLICY pending_confirmations_claim ON public.pending_household_confirmations FOR DELETE
    USING (
        NULLIF(current_setting('app.household_id', true), '') IS NOT NULL
        AND token_hash = decode(NULLIF(current_setting('app.confirmation_token_hash', true), ''), 'hex')
        AND expires_at > statement_timestamp()
    );

-- The definer needs to see, lock and delete expired rows even with forced
-- RLS and a migration role that cannot bypass it. Only the owner gets this scope.
CREATE POLICY pending_confirmations_sweep_read ON public.pending_household_confirmations FOR SELECT
    TO CURRENT_USER USING (expires_at <= statement_timestamp());
CREATE POLICY pending_confirmations_sweep_lock ON public.pending_household_confirmations FOR UPDATE
    TO CURRENT_USER USING (expires_at <= statement_timestamp()) WITH CHECK (false);
CREATE POLICY pending_confirmations_sweep_delete ON public.pending_household_confirmations FOR DELETE
    TO CURRENT_USER USING (expires_at <= statement_timestamp());

-- +goose StatementBegin
CREATE FUNCTION public.sweep_expired_household_confirmations() RETURNS bigint
    LANGUAGE sql
    SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
    WITH gone AS (
        DELETE FROM public.pending_household_confirmations
        WHERE token_hash IN (
            SELECT token_hash FROM public.pending_household_confirmations
            WHERE expires_at <= pg_catalog.statement_timestamp()
            ORDER BY expires_at
            LIMIT 1000
            FOR UPDATE SKIP LOCKED
        )
        RETURNING 1
    )
    SELECT pg_catalog.count(*) FROM gone
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION public.sweep_expired_household_confirmations() FROM PUBLIC;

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
    EXECUTE pg_catalog.format('GRANT SELECT (token_hash, email, name, password_hash, language, time_zone, created_at, expires_at) ON public.pending_household_confirmations TO %I', app);
    EXECUTE pg_catalog.format('GRANT INSERT (token_hash, email, name, password_hash, language, time_zone), DELETE ON public.pending_household_confirmations TO %I', app);
    EXECUTE pg_catalog.format('GRANT EXECUTE ON FUNCTION public.sweep_expired_household_confirmations() TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
SET LOCAL search_path = pg_catalog, pg_temp;
DROP FUNCTION public.sweep_expired_household_confirmations();
DROP TABLE public.pending_household_confirmations;
SET LOCAL search_path TO DEFAULT;
