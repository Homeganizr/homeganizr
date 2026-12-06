-- +goose Up
-- Households and their members: household data. Every row belongs to one
-- household, and row-level security, enabled and forced, lets a transaction
-- see and write only the rows of the household named by the
-- transaction-local setting app.household_id (set by the transactor). An
-- unset or empty setting matches no row. The application role is granted
-- what the app uses and nothing more; it owns nothing.

CREATE TABLE households (
    id         uuid PRIMARY KEY,
    -- An IANA time zone name, checked by the server when the household is
    -- created (a name it can load).
    time_zone  text NOT NULL CHECK (time_zone <> '' AND char_length(time_zone) <= 64),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE members (
    id           uuid PRIMARY KEY,
    household_id uuid NOT NULL REFERENCES households (id) ON DELETE CASCADE,
    -- Trimmed by the server; 1 to 80 characters.
    name         text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
    -- The colour marker (MemberColour in the API contract).
    colour       text NOT NULL CHECK (colour IN ('magenta', 'yellow', 'lime', 'violet', 'sky')),
    -- The member's language (Language in the API contract).
    language     text NOT NULL CHECK (language IN ('en', 'fr', 'es')),
    -- The member who created the household.
    owner        boolean NOT NULL DEFAULT false,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    -- The target of the foreign keys of the identity tables (00003), which
    -- name the member together with its household, so that a credential or a
    -- session can never pair a member with another household.
    CONSTRAINT members_household_member_key UNIQUE (household_id, id),
    -- A colour marker is unique within the household.
    CONSTRAINT members_household_colour_key UNIQUE (household_id, colour)
);

-- One owner per household.
CREATE UNIQUE INDEX members_one_owner_key ON members (household_id) WHERE owner;

ALTER TABLE households ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
ALTER TABLE members ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;

CREATE POLICY households_tenant ON households
    USING (id = NULLIF(current_setting('app.household_id', true), '')::uuid)
    WITH CHECK (id = NULLIF(current_setting('app.household_id', true), '')::uuid);

CREATE POLICY members_tenant ON members
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid)
    WITH CHECK (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);

-- The application role, named by `homeganizr migrate` in the session setting
-- homeganizr.app_role (migrate.app-role), must exist already: migrations
-- never create it.
--
-- The block below builds statements from text and runs them as the migration
-- role, so it must not resolve a name a less trusted role could have planted:
-- a function or operator in schema public that matches its arguments better
-- than the built-in one would run instead. While it runs only pg_catalog is
-- searched, and the tables are named with their schema.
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
    EXECUTE pg_catalog.format('GRANT USAGE ON SCHEMA public TO %I', app);
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT ON public.households TO %I', app);
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT, UPDATE (language, updated_at) ON public.members TO %I', app);
END
$$;
-- +goose StatementEnd

-- Back to the usual search path for what runs after this file in the same
-- transaction (goose records the migration).
SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- Dropping a table drops its policies and the rights granted on it. The
-- right to use schema public, granted above, is taken back by hand, with
-- only pg_catalog searched (see above).
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE USAGE ON SCHEMA public FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

-- Back to the usual search path for what runs after this file in the same
-- transaction (goose records the migration).
SET LOCAL search_path TO DEFAULT;

DROP TABLE public.members;
DROP TABLE public.households;
