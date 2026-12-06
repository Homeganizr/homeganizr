-- +goose Up
-- Rooms: household data, like households and members (00002). Every row
-- belongs to one household, and row-level security, enabled and forced, lets
-- a transaction see and write only the rows of the household named by the
-- transaction-local setting app.household_id. An unset or empty setting
-- matches no row.

CREATE TABLE rooms (
    id           uuid PRIMARY KEY,
    household_id uuid NOT NULL REFERENCES households (id) ON DELETE CASCADE,
    -- As typed, trimmed and normalised (Unicode NFC) by the server; 1 to 40
    -- characters.
    name         text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 40),
    -- What "the same name" means: the name with its default-ignorable code
    -- points removed, its case folded (Unicode full case folding), then
    -- normalised to NFC, computed by the server so that the rule does not
    -- depend on the database's locale or collation. Every writer must compute
    -- it that way.
    name_key     text NOT NULL CHECK (name_key <> ''),
    -- The room's place in the household's order, counted from 0. Deleting a
    -- room leaves a gap: only the order matters, never the number. The
    -- server changes the order of a household only while holding the
    -- household's rooms lock (see the repository); the constraint below is
    -- the second line of defence against two rooms in one place.
    position     integer NOT NULL CHECK (position >= 0),
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    -- Deferred to the end of the transaction, so that a reorder can move
    -- every room in one statement.
    CONSTRAINT rooms_household_position_key UNIQUE (household_id, position) DEFERRABLE INITIALLY DEFERRED,
    -- The target of the foreign keys of what will belong to a room (tasks),
    -- which name the room together with its household.
    CONSTRAINT rooms_household_room_key UNIQUE (household_id, id)
);

-- A name is unique within the household, ignoring case.
CREATE UNIQUE INDEX rooms_household_name_key ON rooms (household_id, name_key);

ALTER TABLE rooms ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;

CREATE POLICY rooms_tenant ON rooms
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid)
    WITH CHECK (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);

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
    -- A room is added, read, renamed, moved and removed.
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT, DELETE, UPDATE (name, name_key, position, updated_at) ON public.rooms TO %I', app);
END
$$;
-- +goose StatementEnd

-- Back to the usual search path for what runs after this file in the same
-- transaction (goose records the migration).
SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- Dropping the table drops its policy, its indexes and the rights granted on it.
DROP TABLE public.rooms;
