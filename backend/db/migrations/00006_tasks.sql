-- +goose Up
-- Tasks and their occurrences: household data, like households, members
-- (00002) and rooms (00004). Every row belongs to one household, and
-- row-level security, enabled and forced, lets a transaction see and write
-- only the rows of the household named by the transaction-local setting
-- app.household_id. An unset or empty setting matches no row.
--
-- Every reference inside the household names the household with the row, so
-- the database itself refuses to pair a task with another household's member
-- or room, or an occurrence with another household's task or member.
-- (Foreign key checks bypass row-level security; the household column in
-- each key is what keeps them inside the household.)

-- A task is the definition: a title, notes, a schedule, an optional member
-- and room.
--
-- The schedule is stored in columns named after its kind. schedule_kind says
-- which kind of rule the task has, and only that kind's columns are set. This
-- version knows one kind, 'one_off', with its mode and date. A later kind
-- adds its own nullable columns (ALTER TABLE ... ADD COLUMN, which rewrites
-- nothing), widens tasks_schedule_kind_check and adds a check like
-- tasks_one_off_shape for its columns; a miss policy is one more column with
-- a default. Nothing here needs to change for that.
CREATE TABLE tasks (
    id            uuid PRIMARY KEY,
    household_id  uuid NOT NULL REFERENCES households (id) ON DELETE CASCADE,
    -- As typed, trimmed and normalised (Unicode NFC) by the server; 1 to 120
    -- characters.
    title         text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    -- NULL when the task has no notes; never an empty text.
    notes         text CHECK (notes IS NULL OR char_length(notes) BETWEEN 1 AND 2000),
    schedule_kind text NOT NULL CONSTRAINT tasks_schedule_kind_check CHECK (schedule_kind IN ('one_off')),
    -- One-off: on a scheduled day, by a deadline, or with no date. Set exactly
    -- when the kind is one_off.
    one_off_mode  text CHECK (one_off_mode IN ('scheduled_day', 'deadline', 'no_date')),
    -- The scheduled day or the deadline; NULL for no date. A real day, never
    -- infinity or -infinity.
    one_off_date  date CHECK (isfinite(one_off_date)),
    -- The member it is given to; NULL for nobody.
    assignee_id   uuid,
    -- Its room; NULL for none.
    room_id       uuid,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT tasks_one_off_shape CHECK (
        (schedule_kind = 'one_off') = (one_off_mode IS NOT NULL)
        AND (one_off_date IS NOT NULL) = (one_off_mode IS NOT NULL AND one_off_mode <> 'no_date')
    ),
    -- Removing a member leaves their tasks unassigned, and removing a room
    -- leaves its tasks without a room: only that column is emptied, never
    -- household_id (PostgreSQL 15's column list for SET NULL).
    CONSTRAINT tasks_assignee_fkey FOREIGN KEY (household_id, assignee_id)
        REFERENCES members (household_id, id) ON DELETE SET NULL (assignee_id),
    CONSTRAINT tasks_room_fkey FOREIGN KEY (household_id, room_id)
        REFERENCES rooms (household_id, id) ON DELETE SET NULL (room_id),
    -- The target of the occurrences' foreign key, which names the task
    -- together with its household.
    CONSTRAINT tasks_household_task_key UNIQUE (household_id, id)
);

-- For the SET NULL actions above: removing a member or a room finds its
-- tasks without reading every task of the deployment.
CREATE INDEX tasks_assignee_idx ON tasks (household_id, assignee_id) WHERE assignee_id IS NOT NULL;
CREATE INDEX tasks_room_idx ON tasks (household_id, room_id) WHERE room_id IS NOT NULL;

-- An occurrence is one instance of a task, to be done on or by its date. It
-- keeps its state forever: open, then done, discarded, expired or superseded.
-- Only open and done are ever shown; the others are kept here only.
CREATE TABLE occurrences (
    id           uuid PRIMARY KEY,
    household_id uuid NOT NULL REFERENCES households (id) ON DELETE CASCADE,
    task_id      uuid NOT NULL,
    state        text NOT NULL CHECK (state IN ('open', 'done', 'discarded', 'expired', 'superseded')),
    -- The occurrence's date (the scheduled day or the deadline); NULL when it
    -- has none. Never infinity or -infinity, like every date here.
    due          date CHECK (isfinite(due)),
    -- For a state change: the day it took effect, in the household's time
    -- zone (the day of the action for done and discarded, the occurrence's own
    -- date for expired, the day of the edit or of the replacing occurrence for
    -- superseded), the member who acted (NULL when nobody did, as always for
    -- expired, or when the member was removed) and when. All NULL while open.
    acted_on     date CHECK (isfinite(acted_on)),
    acted_by     uuid,
    acted_at     timestamptz,
    created_at   timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT occurrences_action_shape CHECK (
        (state = 'open' AND acted_on IS NULL AND acted_by IS NULL AND acted_at IS NULL)
        OR (state <> 'open' AND acted_on IS NOT NULL AND acted_at IS NOT NULL)
    ),
    -- Nobody expires an occurrence: the day passing does.
    CONSTRAINT occurrences_expired_by_nobody CHECK (state <> 'expired' OR acted_by IS NULL),
    CONSTRAINT occurrences_task_fkey FOREIGN KEY (household_id, task_id)
        REFERENCES tasks (household_id, id) ON DELETE CASCADE,
    CONSTRAINT occurrences_acted_by_fkey FOREIGN KEY (household_id, acted_by)
        REFERENCES members (household_id, id) ON DELETE SET NULL (acted_by)
);

-- A task has at most one open occurrence. The household is part of the key
-- (a task belongs to one household, so the rule is the same) so that a
-- transaction naming another household's task meets the foreign key's
-- refusal, as for an unknown task, and never learns that the task exists.
-- It is also the index of what Now reads, what the ceiling on open tasks
-- counts and how a task's open occurrence is found: only open occurrences,
-- by household first.
CREATE UNIQUE INDEX occurrences_one_open_key ON occurrences (household_id, task_id) WHERE state = 'open';

-- For the foreign keys: removing a task (later) finds its occurrences, and
-- removing a member finds the occurrences they acted on.
CREATE INDEX occurrences_task_idx ON occurrences (household_id, task_id);
CREATE INDEX occurrences_acted_by_idx ON occurrences (household_id, acted_by) WHERE acted_by IS NOT NULL;

ALTER TABLE tasks ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
ALTER TABLE occurrences ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;

CREATE POLICY tasks_tenant ON tasks
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid)
    WITH CHECK (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);

CREATE POLICY occurrences_tenant ON occurrences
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
    -- A task is created, read and edited (every field of its definition).
    -- Not removed yet. The UPDATE right also lets a change lock the task's
    -- row (SELECT ... FOR UPDATE).
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT, UPDATE (title, notes, schedule_kind, one_off_mode, one_off_date, assignee_id, room_id, updated_at) ON public.tasks TO %I', app);
    -- An occurrence is opened, read, and changes state (completed, discarded,
    -- superseded, brought back). Never removed.
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT, UPDATE (state, acted_on, acted_by, acted_at) ON public.occurrences TO %I', app);
END
$$;
-- +goose StatementEnd

-- Back to the usual search path for what runs after this file in the same
-- transaction (goose records the migration).
SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- The rights granted above are taken back by hand, then the tables dropped
-- (which drops their policies and indexes), with only pg_catalog searched
-- while the block runs.
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE ALL ON public.occurrences FROM %I', app);
        EXECUTE pg_catalog.format('REVOKE ALL ON public.tasks FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

DROP TABLE public.occurrences;
DROP TABLE public.tasks;
