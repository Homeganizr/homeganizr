-- +goose Up
-- Invites: household data, like households and members (00002). An invite is
-- waiting for the person it names to open its link and choose a password; it
-- is deleted when they join, when the owner withdraws it, or with its
-- household. Expired invites are kept (the ceiling of five people per
-- household, members and invites together, bounds them) until they are sent
-- again or withdrawn.
--
-- Row-level security, enabled and forced, lets a household transaction see
-- and write only the invites of the household named by app.household_id.
-- One question is asked before any household is known: which invite does
-- this link's token belong to. Like a pending household confirmation (00005),
-- it is answered in an identity transaction (no household set) that presents
-- the token's hash in app.invite_token_hash, and sees that one row and
-- nothing else. No setting, no row: no code path can list invites or their
-- addresses across households.
--
-- Whether a link has run out is decided by the server's clock, which also
-- set expires_at, and not by the policies.

CREATE TABLE public.invites (
    id           uuid PRIMARY KEY,
    household_id uuid NOT NULL REFERENCES public.households (id) ON DELETE CASCADE,
    -- The SHA-256 of the link's random token; the token itself is only ever
    -- in the email. Replaced when the invite is sent again.
    token_hash   bytea NOT NULL CHECK (octet_length(token_hash) = 32),
    -- Normalised by the server (trimmed and lower-cased), like credentials'
    -- emails (00003), and checked the same way.
    email        text NOT NULL CHECK (
        email <> '' AND char_length(email) <= 254
        AND email = lower(email COLLATE "C") AND email = btrim(email)
    ),
    -- The name the new member gets; trimmed by the server, 1 to 80
    -- characters like members.name.
    name         text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
    created_at   timestamptz NOT NULL,
    -- When the latest email was handed to delivery, and when its link stops
    -- working.
    sent_at      timestamptz NOT NULL,
    expires_at   timestamptz NOT NULL,
    CONSTRAINT invites_expiry_after_send CHECK (expires_at > sent_at),
    CONSTRAINT invites_sent_after_create CHECK (sent_at >= created_at),
    CONSTRAINT invites_token_hash_key UNIQUE (token_hash),
    -- One waiting invite per address in a household.
    CONSTRAINT invites_household_email_key UNIQUE (household_id, email)
);

ALTER TABLE public.invites ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;

CREATE POLICY invites_tenant ON public.invites
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid)
    WITH CHECK (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);

-- The join screen's lookup: in an identity transaction only, the one invite
-- whose token hash is presented.
CREATE POLICY invites_presented_read ON public.invites FOR SELECT
    USING (
        NULLIF(current_setting('app.household_id', true), '') IS NULL
        AND token_hash = decode(NULLIF(current_setting('app.invite_token_hash', true), ''), 'hex')
    );

-- Members can now be deleted by the application (a removal, below). The
-- household's owner never is: the application refuses it, and this
-- restrictive policy refuses it a second time (such a DELETE matches no row).
-- A household deleted with its members goes by the foreign key's cascade,
-- which runs as the table's owner and is not subject to row-level security.
CREATE POLICY members_owner_kept ON public.members AS RESTRICTIVE FOR DELETE
    USING (NOT owner);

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
    -- An invite is created, listed, sent again (a new token and end),
    -- withdrawn and used up (deleted).
    EXECUTE pg_catalog.format('GRANT SELECT (id, household_id, token_hash, email, name, created_at, sent_at, expires_at) ON public.invites TO %I', app);
    EXECUTE pg_catalog.format('GRANT INSERT (id, household_id, token_hash, email, name, created_at, sent_at, expires_at) ON public.invites TO %I', app);
    EXECUTE pg_catalog.format('GRANT UPDATE (token_hash, sent_at, expires_at), DELETE ON public.invites TO %I', app);
    -- A member is removed by the owner. Their credentials and sessions go
    -- with them (ON DELETE CASCADE, 00003), and their tasks and the
    -- occurrences they acted on lose the reference (ON DELETE SET NULL,
    -- 00006); those actions run as the tables' owner, so no further right
    -- is needed.
    EXECUTE pg_catalog.format('GRANT DELETE ON public.members TO %I', app);
END
$$;
-- +goose StatementEnd

-- Back to the usual search path for what runs after this file in the same
-- transaction (goose records the migration).
SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- The rights granted above are taken back by hand, then the table dropped
-- (which drops its policies and indexes), with only pg_catalog searched
-- while the block runs, and the policy on members dropped.
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE DELETE ON public.members FROM %I', app);
        EXECUTE pg_catalog.format('REVOKE ALL ON public.invites FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

DROP TABLE public.invites;
DROP POLICY members_owner_kept ON public.members;

SET LOCAL search_path TO DEFAULT;
