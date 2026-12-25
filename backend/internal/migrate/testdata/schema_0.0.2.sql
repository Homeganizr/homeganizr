-- +goose Up
-- The whole schema. A server holds one household, so no row says whose it is.
--
-- What a member deletes is kept, marked with when and by whom (deleted_at,
-- deleted_by, or removed_at, removed_by): every query of the app leaves
-- marked rows out itself. The application role may not delete from those
-- tables (the grants at the end), except from devices and invites: the app
-- deletes a device long unused and an invite once it is used. There, only its
-- queries spare the marked rows.

-- The household: one row, or none before the first run.
CREATE TABLE household (
    only_one               boolean PRIMARY KEY DEFAULT true CHECK (only_one),
    time_zone              text NOT NULL CHECK (time_zone <> '' AND char_length(time_zone) <= 64),
    created_at             timestamptz NOT NULL,
    -- When its tasks are next brought up to date: the end of its day.
    roll_forward_at        timestamptz NOT NULL CHECK (isfinite(roll_forward_at)),
    agent_access_enabled   boolean NOT NULL DEFAULT true,
    agent_disabled_tools   text[] NOT NULL DEFAULT '{}' CHECK (cardinality(agent_disabled_tools) <= 200),
    agent_settings_version bigint NOT NULL DEFAULT 0 CHECK (agent_settings_version >= 0),
    CONSTRAINT household_agent_disabled_tools_names CHECK (
        cardinality(agent_disabled_tools) = 0
        OR (array_ndims(agent_disabled_tools) = 1
            AND array_position(agent_disabled_tools, NULL) IS NULL
            AND array_to_string(agent_disabled_tools, ',') ~ '^[a-z][a-z0-9_]{0,63}(,[a-z][a-z0-9_]{0,63})*$'
            AND cardinality(string_to_array(array_to_string(agent_disabled_tools, ','), ',')) = cardinality(agent_disabled_tools)))
);

-- Members --------------------------------------------------------------------

CREATE TABLE members (
    id          uuid PRIMARY KEY,
    name        text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
    colour      text NOT NULL CHECK (colour IN ('magenta', 'yellow', 'lime', 'violet', 'sky')),
    language    text NOT NULL CHECK (language IN ('en', 'fr', 'es')),
    -- The member's choice; NULL follows their language.
    time_format text CHECK (time_format IN ('h12', 'h24')),
    owner       boolean NOT NULL DEFAULT false,
    -- Goes up with each change of what the member sees of themselves and of
    -- the household (the triggers below).
    version     bigint NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_at  timestamptz NOT NULL,
    updated_at  timestamptz NOT NULL,
    deleted_at  timestamptz,
    deleted_by  uuid REFERENCES members (id),
    CONSTRAINT members_deletion_shape CHECK ((deleted_at IS NULL) = (deleted_by IS NULL)),
    CONSTRAINT members_owner_stays CHECK (NOT owner OR deleted_at IS NULL)
);
CREATE UNIQUE INDEX members_one_owner_key ON members (owner) WHERE owner;
-- Five colours, so at most five members.
CREATE UNIQUE INDEX members_colour_key ON members (colour) WHERE deleted_at IS NULL;

-- How a member signs in. retired_at is set when the member is removed: the
-- password goes, and the email is free again.
CREATE TABLE credentials (
    member_id     uuid PRIMARY KEY REFERENCES members (id),
    email         text NOT NULL,
    password_hash text CHECK (password_hash LIKE '$argon2id$%'),
    created_at    timestamptz NOT NULL,
    updated_at    timestamptz NOT NULL,
    retired_at    timestamptz,
    CONSTRAINT credentials_retirement_shape CHECK ((retired_at IS NULL) = (password_hash IS NOT NULL)),
    -- The stored form of an email (service.StoredEmail makes it).
    CONSTRAINT credentials_email_form CHECK (
        email <> '' AND char_length(email) <= 254 AND email = btrim(email)
        AND email = lower(email COLLATE "C") AND email IS NFC NORMALIZED
        AND email !~ '@([^@.]*\.)*xn--[^@]*$')
);
CREATE UNIQUE INDEX credentials_email_key ON credentials (email) WHERE retired_at IS NULL;

-- A browser or a phone a member signed in on. marker_hash is the hash of the
-- marker the device keeps; the member's wrong tries on it are counted here.
CREATE TABLE devices (
    id              uuid PRIMARY KEY,
    member_id       uuid NOT NULL REFERENCES members (id),
    marker_hash     bytea UNIQUE CHECK (octet_length(marker_hash) = 32),
    browser         text NOT NULL CHECK (browser IN ('firefox', 'chrome', 'safari', 'edge', 'app', 'other')),
    system          text NOT NULL CHECK (system IN ('windows', 'mac', 'linux', 'android', 'ios', 'other')),
    created_at      timestamptz NOT NULL CHECK (isfinite(created_at)),
    last_used_at    timestamptz NOT NULL CHECK (isfinite(last_used_at)),
    failures        integer NOT NULL DEFAULT 0 CHECK (failures >= 0),
    level           integer NOT NULL DEFAULT 0 CHECK (level >= 0),
    blocked_until   timestamptz,
    last_failure_at timestamptz,
    counting_since  timestamptz,
    removed_at      timestamptz CHECK (isfinite(removed_at)),
    removed_by      uuid REFERENCES members (id),
    CONSTRAINT devices_removal_shape CHECK ((removed_at IS NULL) = (removed_by IS NULL)),
    CONSTRAINT devices_marker_until_removed CHECK ((removed_at IS NULL) = (marker_hash IS NOT NULL))
);
CREATE INDEX devices_member_idx ON devices (member_id, last_used_at DESC) WHERE removed_at IS NULL;
CREATE INDEX devices_last_used_idx ON devices (last_used_at) WHERE removed_at IS NULL;

-- Being signed in: always on a device, and once on each.
CREATE TABLE sessions (
    token_hash   bytea PRIMARY KEY CHECK (octet_length(token_hash) = 32),
    member_id    uuid NOT NULL REFERENCES members (id),
    device_id    uuid NOT NULL UNIQUE REFERENCES devices (id) ON DELETE CASCADE,
    created_at   timestamptz NOT NULL,
    last_used_at timestamptz NOT NULL,
    expires_at   timestamptz NOT NULL
);
CREATE INDEX sessions_member_idx ON sessions (member_id);
CREATE INDEX sessions_expires_at_idx ON sessions (expires_at);

CREATE TABLE password_resets (
    token_hash bytea PRIMARY KEY CHECK (octet_length(token_hash) = 32),
    member_id  uuid NOT NULL REFERENCES members (id),
    created_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    CONSTRAINT password_resets_lifetime CHECK (expires_at > created_at AND expires_at <= created_at + interval '24 hours')
);
CREATE INDEX password_resets_member_idx ON password_resets (member_id);
CREATE INDEX password_resets_expires_at_idx ON password_resets (expires_at);

-- An invite that waits. The next_ columns hold the link of an email that is
-- being sent again: it takes the place of the first once the mail server
-- accepted it. A used invite is deleted, a withdrawn one is kept, marked.
CREATE TABLE invites (
    id              uuid PRIMARY KEY,
    token_hash      bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
    email           text NOT NULL,
    name            text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 80),
    created_at      timestamptz NOT NULL,
    sent_at         timestamptz NOT NULL CHECK (sent_at >= created_at),
    expires_at      timestamptz NOT NULL CHECK (expires_at > sent_at),
    next_token_hash bytea UNIQUE CHECK (octet_length(next_token_hash) = 32),
    next_sent_at    timestamptz CHECK (next_sent_at >= created_at),
    next_expires_at timestamptz CHECK (next_expires_at > next_sent_at),
    delivery_failed boolean NOT NULL DEFAULT false,
    deleted_at      timestamptz,
    deleted_by      uuid REFERENCES members (id),
    CONSTRAINT invites_deletion_shape CHECK ((deleted_at IS NULL) = (deleted_by IS NULL)),
    CONSTRAINT invites_next_shape CHECK (num_nulls(next_token_hash, next_sent_at, next_expires_at) IN (0, 3)),
    CONSTRAINT invites_next_differs CHECK (next_token_hash <> token_hash),
    CONSTRAINT invites_email_form CHECK (
        email <> '' AND char_length(email) <= 254 AND email = btrim(email)
        AND email = lower(email COLLATE "C") AND email IS NFC NORMALIZED
        AND email !~ '@([^@.]*\.)*xn--[^@]*$')
);
CREATE UNIQUE INDEX invites_email_key ON invites (email) WHERE deleted_at IS NULL;

CREATE TABLE agent_tokens (
    id           uuid PRIMARY KEY,
    member_id    uuid NOT NULL REFERENCES members (id),
    token_hash   bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
    name         text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 60),
    access       text NOT NULL CHECK (access IN ('read', 'read_write')),
    tools        text[] NOT NULL,
    created_at   timestamptz NOT NULL CHECK (isfinite(created_at)),
    expires_at   timestamptz NOT NULL CHECK (isfinite(expires_at)),
    last_used_at timestamptz CHECK (isfinite(last_used_at)),
    revoked_at   timestamptz CHECK (isfinite(revoked_at)),
    revoked_by   uuid REFERENCES members (id),
    CONSTRAINT agent_tokens_lifetime CHECK (expires_at > created_at AND expires_at - created_at <= interval '365 days'),
    CONSTRAINT agent_tokens_revoked_shape CHECK (revoked_at IS NOT NULL OR revoked_by IS NULL),
    CONSTRAINT agent_tokens_tools_names CHECK (
        cardinality(tools) BETWEEN 1 AND 200
        AND array_ndims(tools) = 1
        AND array_position(tools, NULL) IS NULL
        AND array_to_string(tools, ',') ~ '^[a-z][a-z0-9_]{0,63}(,[a-z][a-z0-9_]{0,63})*$'
        AND cardinality(string_to_array(array_to_string(tools, ','), ',')) = cardinality(tools))
);
CREATE INDEX agent_tokens_member_idx ON agent_tokens (member_id, created_at DESC);

-- Places and things ----------------------------------------------------------

-- The tree of places. Its top, the one place without a parent, is Home.
CREATE TABLE places (
    id            uuid PRIMARY KEY,
    parent_id     uuid REFERENCES places (id),
    name          text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 40),
    -- The name as names are compared (service.placeNameKey).
    name_key      text NOT NULL CHECK (name_key <> ''),
    position      integer NOT NULL CHECK (position >= 0),
    -- The position while the place is current: a deleted one takes none.
    live_position integer GENERATED ALWAYS AS (CASE WHEN deleted_at IS NULL THEN position END) STORED,
    created_at    timestamptz NOT NULL,
    updated_at    timestamptz NOT NULL,
    deleted_at    timestamptz,
    deleted_by    uuid REFERENCES members (id),
    CONSTRAINT places_deletion_shape CHECK ((deleted_at IS NULL) = (deleted_by IS NULL)),
    CONSTRAINT places_home_stays CHECK (parent_id IS NOT NULL OR deleted_at IS NULL),
    CONSTRAINT places_not_in_itself CHECK (parent_id <> id),
    -- Checked at commit, so that a new order can be written row by row.
    CONSTRAINT places_parent_position_key UNIQUE (parent_id, live_position) DEFERRABLE INITIALLY DEFERRED
);
CREATE UNIQUE INDEX places_one_home_key ON places ((true)) WHERE parent_id IS NULL;
CREATE UNIQUE INDEX places_parent_name_key ON places (parent_id, name_key) WHERE deleted_at IS NULL;

CREATE TABLE items (
    id         uuid PRIMARY KEY,
    place_id   uuid NOT NULL REFERENCES places (id),
    name       text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
    -- What lists are sorted by (service.itemNameKey).
    name_key   text COLLATE "C" NOT NULL CHECK (char_length(name_key) <= 120),
    notes      text NOT NULL DEFAULT '' CHECK (char_length(notes) <= 2000),
    quantity   integer,
    minimum    integer CHECK (minimum BETWEEN 0 AND 9999),
    expires_on date CHECK (expires_on BETWEEN '1900-01-01' AND '9999-12-31'),
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    deleted_at timestamptz,
    deleted_by uuid REFERENCES members (id),
    CONSTRAINT items_quantity_range CHECK (quantity BETWEEN 0 AND 9999),
    CONSTRAINT items_deletion_shape CHECK ((deleted_at IS NULL) = (deleted_by IS NULL))
);
CREATE INDEX items_current_idx ON items (place_id, name_key, id) WHERE deleted_at IS NULL;
CREATE INDEX items_expiring_idx ON items (expires_on, name_key, id) WHERE deleted_at IS NULL AND expires_on IS NOT NULL;
CREATE INDEX items_low_idx ON items (name_key, id) WHERE deleted_at IS NULL AND quantity < minimum;

-- The picture of a place or of an item: at most one each. Its files are in
-- the picture store, under storage_key.
CREATE TABLE pictures (
    id          uuid PRIMARY KEY,
    place_id    uuid CONSTRAINT pictures_one_a_place UNIQUE REFERENCES places (id),
    item_id     uuid CONSTRAINT pictures_one_an_item UNIQUE REFERENCES items (id),
    storage_key text NOT NULL CONSTRAINT pictures_own_files UNIQUE CHECK (storage_key ~ '^[0-9a-f]{32}$'),
    width       integer NOT NULL CHECK (width BETWEEN 1 AND 1600),
    height      integer NOT NULL CHECK (height BETWEEN 1 AND 1600),
    created_at  timestamptz NOT NULL,
    CONSTRAINT pictures_of_one_thing CHECK (num_nonnulls(place_id, item_id) = 1)
);

-- Files to erase from the picture store at due_at. Files are listed here
-- before they are written, and leave the list when their picture is stored:
-- a request that dies in between leaves no file behind for good.
CREATE TABLE picture_erasures (
    storage_key text PRIMARY KEY CHECK (storage_key ~ '^[0-9a-f]{32}$'),
    due_at      timestamptz NOT NULL,
    erasing     boolean NOT NULL DEFAULT false,
    attempts    integer NOT NULL DEFAULT 0
);
CREATE INDEX picture_erasures_due_idx ON picture_erasures (due_at);

-- Tasks ----------------------------------------------------------------------

CREATE TABLE tasks (
    id                         uuid PRIMARY KEY,
    title                      text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    notes                      text CHECK (char_length(notes) BETWEEN 1 AND 2000),
    assignee_id                uuid REFERENCES members (id),
    place_id                   uuid REFERENCES places (id),

    schedule_kind              text NOT NULL CHECK (schedule_kind IN ('one_off', 'after_completion', 'calendar')),
    one_off_mode               text CHECK (one_off_mode IN ('scheduled_day', 'deadline', 'no_date')),
    one_off_date               date CHECK (isfinite(one_off_date)),
    after_completion_every     integer CHECK (after_completion_every BETWEEN 1 AND 999),
    after_completion_unit      text CHECK (after_completion_unit IN ('days', 'weeks', 'months', 'years')),
    after_completion_first_due date CHECK (isfinite(after_completion_first_due)),
    calendar_pattern           text CHECK (calendar_pattern IN ('interval', 'weekdays', 'day_of_month', 'nth_weekday')),
    calendar_every             integer CHECK (calendar_every BETWEEN 1 AND 999),
    calendar_unit              text CHECK (calendar_unit IN ('days', 'weeks', 'months', 'years')),
    -- One bit a day, Monday the lowest.
    calendar_weekdays          smallint CHECK (calendar_weekdays BETWEEN 1 AND 127),
    calendar_day_of_month      smallint CHECK (calendar_day_of_month BETWEEN 1 AND 31),
    calendar_ordinal           smallint CHECK (calendar_ordinal IN (1, 2, 3, 4, -1)),
    calendar_weekday           text CHECK (calendar_weekday IN ('monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday')),
    calendar_from              date CHECK (isfinite(calendar_from)),
    schedule_end               date CHECK (isfinite(schedule_end)),
    miss_policy                text NOT NULL DEFAULT 'stays_until_handled' CHECK (miss_policy IN ('auto_discard', 'stays_until_handled')),
    time_of_day                time,

    created_at                 timestamptz NOT NULL,
    updated_at                 timestamptz NOT NULL,
    paused_at                  timestamptz CHECK (isfinite(paused_at)),
    deleted_at                 timestamptz CHECK (isfinite(deleted_at)),
    -- Empty again when that member is removed.
    deleted_by                 uuid REFERENCES members (id),

    CONSTRAINT tasks_one_off_shape CHECK (
        (schedule_kind = 'one_off') = (one_off_mode IS NOT NULL)
        AND (one_off_date IS NOT NULL) = (one_off_mode IS NOT NULL AND one_off_mode <> 'no_date')),
    CONSTRAINT tasks_after_completion_shape CHECK (
        (schedule_kind = 'after_completion') = (after_completion_every IS NOT NULL)
        AND num_nulls(after_completion_every, after_completion_unit, after_completion_first_due) IN (0, 3)),
    CONSTRAINT tasks_calendar_shape CHECK (
        (schedule_kind = 'calendar') = (calendar_pattern IS NOT NULL)
        AND num_nulls(calendar_pattern, calendar_every, calendar_from) IN (0, 3)
        AND (calendar_unit IS NOT NULL) = (calendar_pattern IS NOT DISTINCT FROM 'interval')
        AND (calendar_weekdays IS NOT NULL) = (calendar_pattern IS NOT DISTINCT FROM 'weekdays')
        AND (calendar_day_of_month IS NOT NULL) = (calendar_pattern IS NOT DISTINCT FROM 'day_of_month')
        AND (calendar_ordinal IS NOT NULL) = (calendar_pattern IS NOT DISTINCT FROM 'nth_weekday')
        AND (calendar_weekday IS NOT NULL) = (calendar_pattern IS NOT DISTINCT FROM 'nth_weekday')),
    CONSTRAINT tasks_schedule_end_shape CHECK (
        schedule_end IS NULL
        OR (schedule_kind = 'after_completion' AND schedule_end >= after_completion_first_due)
        OR (schedule_kind = 'calendar' AND schedule_end >= calendar_from)),
    CONSTRAINT tasks_time_of_day_minute CHECK (time_of_day < '24:00' AND date_part('second', time_of_day) = 0),
    CONSTRAINT tasks_undated_one_off CHECK (
        one_off_mode IS DISTINCT FROM 'no_date' OR (time_of_day IS NULL AND miss_policy = 'stays_until_handled')),
    CONSTRAINT tasks_paused_repeating CHECK (paused_at IS NULL OR schedule_kind <> 'one_off'),
    CONSTRAINT tasks_deleted_by_shape CHECK (deleted_at IS NOT NULL OR deleted_by IS NULL)
);
CREATE INDEX tasks_assignee_idx ON tasks (assignee_id) WHERE assignee_id IS NOT NULL;
CREATE INDEX tasks_place_idx ON tasks (place_id) WHERE place_id IS NOT NULL;
CREATE INDEX tasks_deleted_by_idx ON tasks (deleted_by) WHERE deleted_by IS NOT NULL;
CREATE INDEX tasks_paused_idx ON tasks (id) WHERE paused_at IS NOT NULL AND deleted_at IS NULL;

-- One time a task is to be done. A task has at most one open occurrence. An
-- occurrence that ended without anyone acting stays in the database only: the
-- app never shows it.
CREATE TABLE occurrences (
    id         uuid PRIMARY KEY,
    task_id    uuid NOT NULL REFERENCES tasks (id),
    state      text NOT NULL CHECK (state IN ('open', 'done', 'discarded', 'expired', 'superseded')),
    due        date CHECK (isfinite(due)),
    acted_on   date CHECK (isfinite(acted_on)),
    -- Empty when nobody acted, and once that member is removed.
    acted_by   uuid REFERENCES members (id),
    acted_at   timestamptz,
    -- The occurrence whose end opened this one: what an undo takes back.
    follows_id uuid,
    created_at timestamptz NOT NULL,
    CONSTRAINT occurrences_task_occurrence_key UNIQUE (task_id, id),
    CONSTRAINT occurrences_follows_fkey FOREIGN KEY (task_id, follows_id) REFERENCES occurrences (task_id, id),
    CONSTRAINT occurrences_follows_other CHECK (follows_id <> id),
    CONSTRAINT occurrences_action_shape CHECK (
        (state = 'open' AND num_nonnulls(acted_on, acted_by, acted_at) = 0)
        OR (state <> 'open' AND acted_on IS NOT NULL AND acted_at IS NOT NULL)),
    CONSTRAINT occurrences_expired_by_nobody CHECK (state <> 'expired' OR acted_by IS NULL),
    CONSTRAINT occurrences_expired_on_its_day CHECK (state <> 'expired' OR (due IS NOT NULL AND acted_on = due))
);
CREATE UNIQUE INDEX occurrences_one_open_key ON occurrences (task_id) WHERE state = 'open';
CREATE UNIQUE INDEX occurrences_follows_key ON occurrences (follows_id) WHERE follows_id IS NOT NULL;
CREATE INDEX occurrences_task_idx ON occurrences (task_id, created_at DESC, id DESC);
CREATE INDEX occurrences_task_completions_idx ON occurrences (task_id, acted_at DESC, id DESC) WHERE state = 'done';
CREATE INDEX occurrences_acted_by_idx ON occurrences (acted_by) WHERE acted_by IS NOT NULL;

-- The items a task names. A link taken away is kept, marked: by an edit of
-- the task, or because the task or the item was deleted.
CREATE TABLE task_items (
    id         uuid PRIMARY KEY,
    task_id    uuid NOT NULL REFERENCES tasks (id),
    item_id    uuid NOT NULL REFERENCES items (id),
    created_at timestamptz NOT NULL,
    deleted_at timestamptz CHECK (isfinite(deleted_at)),
    -- Empty again when that member is removed, as for a task.
    deleted_by uuid REFERENCES members (id),
    CONSTRAINT task_items_deleted_by_shape CHECK (deleted_at IS NOT NULL OR deleted_by IS NULL)
);
CREATE UNIQUE INDEX task_items_current_key ON task_items (task_id, item_id) WHERE deleted_at IS NULL;
CREATE INDEX task_items_item_idx ON task_items (item_id) WHERE deleted_at IS NULL;
CREATE INDEX task_items_deleted_by_idx ON task_items (deleted_by) WHERE deleted_by IS NOT NULL;

-- Rules a constraint cannot say ----------------------------------------------

-- Every change to a member, and every change to the household's time zone,
-- makes the member's version go up.
-- +goose StatementBegin
CREATE FUNCTION members_add_version() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.version := OLD.version + 1;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER members_add_version BEFORE UPDATE ON members
    FOR EACH ROW EXECUTE FUNCTION members_add_version();

-- +goose StatementBegin
CREATE FUNCTION household_zone_moves_members() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    -- The trigger above replaces the value: it adds one.
    UPDATE members SET version = version WHERE deleted_at IS NULL;
    RETURN NULL;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER household_zone_moves_members AFTER UPDATE OF time_zone ON household
    FOR EACH ROW WHEN (OLD.time_zone IS DISTINCT FROM NEW.time_zone)
    EXECUTE FUNCTION household_zone_moves_members();

-- A new reference names a member who is not removed, or a place that is
-- current and not Home. The row is held until commit, so that it cannot be
-- removed meanwhile. The triggers leave out an empty reference.
-- +goose StatementBegin
CREATE FUNCTION require_live_member() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    member uuid := (to_jsonb(NEW) ->> TG_ARGV[0])::uuid;
BEGIN
    PERFORM 1 FROM members WHERE id = member AND deleted_at IS NULL FOR KEY SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'the member is removed or does not exist'
            USING ERRCODE = 'foreign_key_violation', TABLE = TG_TABLE_NAME, CONSTRAINT = TG_TABLE_NAME || '_' || TG_ARGV[0] || '_fkey';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER credentials_live_member AFTER INSERT OR UPDATE OF member_id ON credentials
    FOR EACH ROW EXECUTE FUNCTION require_live_member('member_id');
CREATE TRIGGER devices_live_member AFTER INSERT OR UPDATE OF member_id ON devices
    FOR EACH ROW EXECUTE FUNCTION require_live_member('member_id');
CREATE TRIGGER sessions_live_member AFTER INSERT OR UPDATE OF member_id ON sessions
    FOR EACH ROW EXECUTE FUNCTION require_live_member('member_id');
CREATE TRIGGER password_resets_live_member AFTER INSERT OR UPDATE OF member_id ON password_resets
    FOR EACH ROW EXECUTE FUNCTION require_live_member('member_id');
CREATE TRIGGER agent_tokens_live_member AFTER INSERT OR UPDATE OF member_id ON agent_tokens
    FOR EACH ROW EXECUTE FUNCTION require_live_member('member_id');
CREATE TRIGGER agent_tokens_live_revoker AFTER INSERT OR UPDATE OF revoked_by ON agent_tokens
    FOR EACH ROW WHEN (NEW.revoked_by IS NOT NULL) EXECUTE FUNCTION require_live_member('revoked_by');
CREATE TRIGGER tasks_live_assignee AFTER INSERT OR UPDATE OF assignee_id ON tasks
    FOR EACH ROW WHEN (NEW.assignee_id IS NOT NULL) EXECUTE FUNCTION require_live_member('assignee_id');
CREATE TRIGGER tasks_live_deleter AFTER INSERT OR UPDATE OF deleted_by ON tasks
    FOR EACH ROW WHEN (NEW.deleted_by IS NOT NULL) EXECUTE FUNCTION require_live_member('deleted_by');
CREATE TRIGGER task_items_live_deleter AFTER INSERT OR UPDATE OF deleted_by ON task_items
    FOR EACH ROW WHEN (NEW.deleted_by IS NOT NULL) EXECUTE FUNCTION require_live_member('deleted_by');
CREATE TRIGGER occurrences_live_actor AFTER INSERT OR UPDATE OF acted_by ON occurrences
    FOR EACH ROW WHEN (NEW.acted_by IS NOT NULL) EXECUTE FUNCTION require_live_member('acted_by');

-- +goose StatementBegin
CREATE FUNCTION tasks_at_a_current_place() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM places WHERE id = NEW.place_id AND parent_id IS NOT NULL AND deleted_at IS NULL FOR KEY SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'a task is at a current place that is not Home'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'tasks', CONSTRAINT = 'tasks_place_id_fkey';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER tasks_current_place AFTER INSERT OR UPDATE OF place_id ON tasks
    FOR EACH ROW WHEN (NEW.place_id IS NOT NULL) EXECUTE FUNCTION tasks_at_a_current_place();

-- +goose StatementBegin
CREATE FUNCTION items_in_a_current_place() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM places WHERE id = NEW.place_id AND deleted_at IS NULL FOR KEY SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'an item is kept in a current place'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'items', CONSTRAINT = 'items_place_id_fkey';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER items_current_place BEFORE INSERT OR UPDATE OF place_id ON items
    FOR EACH ROW EXECUTE FUNCTION items_in_a_current_place();

-- A current link is between a current task and a current item. Both rows are
-- held FOR SHARE: a deletion only updates its row, which KEY SHARE would let
-- through.
-- +goose StatementBegin
CREATE FUNCTION task_items_between_current_rows() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM tasks WHERE id = NEW.task_id AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'only a current task names items'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'task_items', CONSTRAINT = 'task_items_task_id_fkey';
    END IF;
    PERFORM 1 FROM items WHERE id = NEW.item_id AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'a task names current items'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'task_items', CONSTRAINT = 'task_items_item_id_fkey';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER task_items_current_rows AFTER INSERT OR UPDATE OF task_id, item_id, deleted_at ON task_items
    FOR EACH ROW WHEN (NEW.deleted_at IS NULL) EXECUTE FUNCTION task_items_between_current_rows();

-- +goose StatementBegin
CREATE FUNCTION agent_tokens_revocation_is_final() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.revoked_at IS NOT NULL AND NEW.revoked_at IS DISTINCT FROM OLD.revoked_at THEN
        RAISE EXCEPTION 'a revoked agent token stays revoked'
            USING ERRCODE = 'check_violation', TABLE = 'agent_tokens', COLUMN = 'revoked_at';
    END IF;
    -- Who revoked it may be forgotten (a member who is removed), not changed.
    IF OLD.revoked_at IS NOT NULL AND NEW.revoked_by IS NOT NULL AND NEW.revoked_by IS DISTINCT FROM OLD.revoked_by THEN
        RAISE EXCEPTION 'who revoked an agent token is not rewritten'
            USING ERRCODE = 'check_violation', TABLE = 'agent_tokens', COLUMN = 'revoked_by';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER agent_tokens_revocation_is_final BEFORE UPDATE OF revoked_at, revoked_by ON agent_tokens
    FOR EACH ROW EXECUTE FUNCTION agent_tokens_revocation_is_final();

-- The places stay one tree under Home, at most 10 places deep.
-- +goose StatementBegin
CREATE FUNCTION places_hold_the_tree() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    above uuid := NEW.parent_id;
    next_above uuid;
    depth integer := 1; -- the places from Home down to NEW, NEW included
    level uuid[]; -- the places of one level below NEW
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.parent_id IS NOT DISTINCT FROM OLD.parent_id THEN
            RETURN NEW;
        END IF;
        IF OLD.parent_id IS NULL OR NEW.parent_id IS NULL THEN
            RAISE EXCEPTION 'Home is not moved and no place becomes Home'
                USING ERRCODE = 'check_violation', TABLE = 'places', CONSTRAINT = 'places_home_is_fixed';
        END IF;
    ELSIF NEW.parent_id IS NULL THEN
        RETURN NEW; -- Home; places_one_home_key refuses a second
    END IF;

    -- The lock of the app (LockPlaces). The statements below each see what
    -- was committed before them, so the tree is read as it is now.
    PERFORM pg_advisory_xact_lock(hashtextextended('homeganizr.places', 0));

    WHILE above IS NOT NULL LOOP
        IF above = NEW.id THEN
            RAISE EXCEPTION 'a place cannot be inside itself'
                USING ERRCODE = 'check_violation', TABLE = 'places', CONSTRAINT = 'places_no_cycle';
        END IF;
        depth := depth + 1;
        IF depth > 10 THEN
            RAISE EXCEPTION 'a path has at most 10 places'
                USING ERRCODE = 'check_violation', TABLE = 'places', CONSTRAINT = 'places_max_depth';
        END IF;
        SELECT p.parent_id INTO next_above FROM places p WHERE p.id = above AND p.deleted_at IS NULL;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'the parent is not a current place'
                USING ERRCODE = 'foreign_key_violation', TABLE = 'places', CONSTRAINT = 'places_parent_id_fkey';
        END IF;
        above := next_above;
    END LOOP;

    IF TG_OP = 'INSERT' THEN
        RETURN NEW;
    END IF;

    -- A move to the place that holds the old parent shortens every path, so
    -- what is below NEW needs no reading. Deleting a place makes this move for
    -- each place it held.
    SELECT p.parent_id INTO next_above FROM places p WHERE p.id = OLD.parent_id;
    IF next_above = NEW.parent_id THEN
        RETURN NEW;
    END IF;

    -- One level at a time: PostgreSQL cannot estimate a recursion, and may
    -- spend longer on preparing one than on running it.
    level := ARRAY[NEW.id];
    LOOP
        SELECT array_agg(p.id) INTO level FROM places p WHERE p.parent_id = ANY (level) AND p.deleted_at IS NULL;
        EXIT WHEN level IS NULL;
        depth := depth + 1;
        IF depth > 10 THEN
            RAISE EXCEPTION 'a path has at most 10 places'
                USING ERRCODE = 'check_violation', TABLE = 'places', CONSTRAINT = 'places_max_depth';
        END IF;
    END LOOP;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER places_tree BEFORE INSERT OR UPDATE OF parent_id ON places
    FOR EACH ROW EXECUTE FUNCTION places_hold_the_tree();

-- A picture belongs to a current place or item, and goes with it.
-- +goose StatementBegin
CREATE FUNCTION picture_of_a_current_thing() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.place_id IS NOT NULL THEN
        PERFORM 1 FROM places WHERE id = NEW.place_id AND deleted_at IS NULL FOR SHARE;
    ELSE
        PERFORM 1 FROM items WHERE id = NEW.item_id AND deleted_at IS NULL FOR SHARE;
    END IF;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'a picture belongs to a current place or item'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'pictures', CONSTRAINT = 'pictures_current_thing';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER pictures_current_thing BEFORE INSERT ON pictures
    FOR EACH ROW EXECUTE FUNCTION picture_of_a_current_thing();

-- +goose StatementBegin
CREATE FUNCTION picture_goes_with_its_thing() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_TABLE_NAME = 'places' THEN
        DELETE FROM pictures WHERE place_id = NEW.id;
    ELSE
        DELETE FROM pictures WHERE item_id = NEW.id;
    END IF;
    RETURN NULL;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER places_deleted_picture AFTER UPDATE OF deleted_at ON places
    FOR EACH ROW WHEN (NEW.deleted_at IS NOT NULL) EXECUTE FUNCTION picture_goes_with_its_thing();
CREATE TRIGGER items_deleted_picture AFTER UPDATE OF deleted_at ON items
    FOR EACH ROW WHEN (NEW.deleted_at IS NOT NULL) EXECUTE FUNCTION picture_goes_with_its_thing();

-- The files of a stored picture leave the list of files to erase, and come
-- back to it when the picture is deleted.
-- +goose StatementBegin
CREATE FUNCTION picture_takes_its_files() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM picture_erasures WHERE storage_key = NEW.storage_key AND NOT erasing;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'the files of a picture are planned before they are used'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'pictures', CONSTRAINT = 'pictures_planned_files';
    END IF;
    RETURN NULL;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER pictures_planned_files AFTER INSERT ON pictures
    FOR EACH ROW EXECUTE FUNCTION picture_takes_its_files();

-- +goose StatementBegin
CREATE FUNCTION picture_leaves_its_files() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO picture_erasures (storage_key, due_at) VALUES (OLD.storage_key, '-infinity');
    RETURN NULL;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER pictures_files_to_erase AFTER DELETE ON pictures
    FOR EACH ROW EXECUTE FUNCTION picture_leaves_its_files();

-- The application role ---------------------------------------------------------

-- The app reads and writes rows and cannot change the schema. It cannot
-- delete what is only ever marked as deleted, nor change a picture, which is
-- replaced by another. migrate gives the role's name in the setting and has
-- checked that the role exists.
-- +goose StatementBegin
DO $$
DECLARE
    app text := current_setting('homeganizr.app_role');
BEGIN
    IF app = CURRENT_USER THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    EXECUTE format('GRANT USAGE ON SCHEMA public TO %I', app);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE ON household, members, credentials, agent_tokens, places, items, tasks, task_items TO %I', app);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON devices, sessions, password_resets, invites, occurrences, picture_erasures TO %I', app);
    EXECUTE format('GRANT SELECT, INSERT, DELETE ON pictures TO %I', app);
END
$$;
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
DO $$
BEGIN
    EXECUTE format('REVOKE USAGE ON SCHEMA public FROM %I', current_setting('homeganizr.app_role'));
END
$$;
-- +goose StatementEnd
DROP TABLE task_items, occurrences, tasks, picture_erasures, pictures, items, places, agent_tokens, invites,
    password_resets, sessions, devices, credentials, members, household;
DROP FUNCTION members_add_version, household_zone_moves_members, require_live_member, tasks_at_a_current_place,
    items_in_a_current_place, task_items_between_current_rows, agent_tokens_revocation_is_final, places_hold_the_tree, picture_of_a_current_thing,
    picture_goes_with_its_thing, picture_takes_its_files, picture_leaves_its_files;
