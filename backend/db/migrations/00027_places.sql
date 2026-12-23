-- +goose Up
-- Rooms become the first level of a tree of places (docs/places.md).
--
-- The rooms table is renamed: every room, removed ones included, keeps its
-- row, its id, its name and its position, and gets a parent: Home, one new
-- row per household. Tasks keep pointing at the same rows. "Room" stays the
-- word for a place directly under Home; nothing stores it.
--
-- What the database itself refuses, whatever code writes:
--   * a second Home (places_one_home_key), a Home that is deleted
--     (places_home_stays) or given a parent (the trigger);
--   * two current places with one name key inside one parent
--     (places_parent_name_key), or in one position (places_parent_position_key);
--   * a cycle, a path longer than 10 places, Home included, and a parent
--     that is deleted or of another household (the trigger). The trigger
--     takes the household's lock on its places before it reads the tree, so
--     two changes that are each fine alone are checked one after the other.
SET LOCAL search_path = pg_catalog, pg_temp;

DROP FUNCTION public.remove_room(uuid, uuid, uuid, timestamptz);
DROP TRIGGER tasks_live_room ON public.tasks;

ALTER TABLE public.rooms RENAME TO places;
ALTER TABLE public.places DROP CONSTRAINT rooms_household_position_key;
DROP INDEX public.rooms_household_name_key;
ALTER POLICY rooms_tenant ON public.places RENAME TO places_tenant;
ALTER POLICY rooms_live ON public.places RENAME TO places_live;
ALTER TABLE public.places RENAME CONSTRAINT rooms_household_room_key TO places_household_place_key;
ALTER TABLE public.tasks RENAME COLUMN room_id TO place_id;
ALTER TABLE public.tasks RENAME CONSTRAINT tasks_room_fkey TO tasks_place_fkey;
ALTER INDEX public.tasks_room_idx RENAME TO tasks_place_idx;
-- The names PostgreSQL chose itself (they depend on its version).
-- +goose StatementBegin
DO $$
DECLARE
    c name;
BEGIN
    FOR c IN SELECT conname FROM pg_catalog.pg_constraint
        WHERE conrelid = 'public.places'::regclass AND conname LIKE 'rooms\_%'
    LOOP
        EXECUTE pg_catalog.format('ALTER TABLE public.places RENAME CONSTRAINT %I TO %I', c, 'places_' || substr(c, 7));
    END LOOP;
END
$$;
-- +goose StatementEnd

ALTER TABLE public.places ADD COLUMN parent_id uuid;

-- The migration writes the rows of every household, which the forced
-- policies hide from the tables' owner too. They are forced again below, in
-- the same transaction.
ALTER TABLE public.households NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.places NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.agent_tokens NO FORCE ROW LEVEL SECURITY;

-- Home, with a version 7 id like every stored id: the milliseconds of now
-- over the first six bytes of a random (version 4) id, and the version's
-- two differing bits set.
-- The update sees the table as it was before the insert, so it reaches the
-- rooms and not Home.
WITH home AS (
    INSERT INTO public.places (id, household_id, name, name_key, position)
    SELECT encode(set_bit(set_bit(overlay(uuid_send(gen_random_uuid())
            PLACING substring(int8send((extract(epoch FROM clock_timestamp()) * 1000)::bigint) FROM 3) FROM 1 FOR 6),
            52, 1), 53, 1), 'hex')::uuid,
        h.id, 'Home', 'home', 0
    FROM public.households h
    RETURNING id, household_id
)
UPDATE public.places r SET parent_id = home.id
FROM home
WHERE home.household_id = r.household_id;

-- The room tools of agents became the place tools. A tool the household
-- switched off stays off under its new name, and a token keeps what it was
-- given, no more. Moving a place is new: it is off wherever ordering was
-- off, and no token gains it.
UPDATE public.households SET
    agent_disabled_tools = array_replace(array_replace(array_replace(array_replace(array_replace(agent_disabled_tools,
        'list_rooms', 'list_places'), 'create_room', 'create_place'), 'rename_room', 'rename_place'),
        'delete_room', 'delete_place'), 'reorder_rooms', 'reorder_places')
        || CASE WHEN 'reorder_rooms' = ANY (agent_disabled_tools) AND NOT 'move_place' = ANY (agent_disabled_tools)
            THEN '{move_place}'::text[] ELSE '{}'::text[] END,
    agent_settings_version = agent_settings_version + 1
WHERE agent_disabled_tools && '{list_rooms,create_room,rename_room,delete_room,reorder_rooms}'::text[];
UPDATE public.agent_tokens SET
    tools = array_replace(array_replace(array_replace(array_replace(array_replace(tools,
        'list_rooms', 'list_places'), 'create_room', 'create_place'), 'rename_room', 'rename_place'),
        'delete_room', 'delete_place'), 'reorder_rooms', 'reorder_places')
WHERE tools && '{list_rooms,create_room,rename_room,delete_room,reorder_rooms}'::text[];

ALTER TABLE public.places
    -- The place that holds it; NULL for Home, and only for Home.
    ADD CONSTRAINT places_parent_fkey FOREIGN KEY (household_id, parent_id)
        REFERENCES public.places (household_id, id),
    ADD CONSTRAINT places_not_in_itself CHECK (parent_id <> id),
    ADD CONSTRAINT places_home_stays CHECK (parent_id IS NOT NULL OR deleted_at IS NULL),
    -- Deferred, so that an order is written row by row. A deleted place has
    -- no live_position (00013). Also the index that finds a place's children.
    -- This key and places_parent_name_key are by the parent alone: an id is
    -- unique in the whole table, and places_parent_fkey keeps a parent in the
    -- household. With the household in front, missing or old statistics would
    -- make them look as good for finding a place by its id as the key on ids,
    -- and each such lookup would read all the household's places.
    ADD CONSTRAINT places_parent_position_key UNIQUE (parent_id, live_position)
        DEFERRABLE INITIALLY DEFERRED;
CREATE UNIQUE INDEX places_one_home_key ON public.places (household_id) WHERE parent_id IS NULL;
CREATE UNIQUE INDEX places_parent_name_key ON public.places (parent_id, name_key) WHERE deleted_at IS NULL;

ALTER TABLE public.agent_tokens FORCE ROW LEVEL SECURITY;
ALTER TABLE public.places FORCE ROW LEVEL SECURITY;
ALTER TABLE public.households FORCE ROW LEVEL SECURITY;

-- Holds the shape of the tree. It runs as the writer, under row-level
-- security: a parent of another household is not found.
-- +goose StatementBegin
CREATE FUNCTION public.places_hold_the_tree() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path = pg_catalog, pg_temp
AS $$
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
    PERFORM pg_advisory_xact_lock(hashtextextended('homeganizr.places:' || NEW.household_id::text, 0));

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
        SELECT p.parent_id INTO next_above FROM public.places p
        WHERE p.household_id = NEW.household_id AND p.id = above AND p.deleted_at IS NULL;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'the parent is not a current place of the household'
                USING ERRCODE = 'foreign_key_violation', TABLE = 'places', CONSTRAINT = 'places_parent_fkey';
        END IF;
        above := next_above;
    END LOOP;

    IF TG_OP = 'INSERT' THEN
        RETURN NEW;
    END IF;

    -- A move to the place that holds the old parent shortens every path, so
    -- what is below NEW needs no reading. remove_place makes this move for
    -- each place it moves up, so it is found by an id: a search by parent
    -- could read, each time, all the places already moved.
    SELECT p.parent_id INTO next_above FROM public.places p
    WHERE p.household_id = NEW.household_id AND p.id = OLD.parent_id;
    IF next_above = NEW.parent_id THEN
        RETURN NEW;
    END IF;

    -- One level at a time: PostgreSQL cannot estimate a recursion, and may
    -- spend longer on preparing one than on running it.
    level := ARRAY[NEW.id];
    LOOP
        SELECT array_agg(p.id) INTO level FROM public.places p
        WHERE p.household_id = NEW.household_id AND p.parent_id = ANY (level) AND p.deleted_at IS NULL;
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
REVOKE ALL ON FUNCTION public.places_hold_the_tree() FROM PUBLIC;
CREATE TRIGGER places_tree BEFORE INSERT OR UPDATE OF parent_id ON public.places
    FOR EACH ROW EXECUTE FUNCTION public.places_hold_the_tree();

-- 00013's check of a reference, for a task's place instead of its room. Home
-- is refused: a task there has no place. (Home stays Home, so what holds when
-- the task is written stays true.)
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION public.require_live_reference() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    column_name text := TG_ARGV[0];
    target_id uuid;
BEGIN
    CASE column_name
        WHEN 'assignee_id' THEN target_id := NEW.assignee_id;
        WHEN 'place_id' THEN target_id := NEW.place_id;
        WHEN 'deleted_by' THEN target_id := NEW.deleted_by;
        WHEN 'acted_by' THEN target_id := NEW.acted_by;
        WHEN 'member_id' THEN target_id := NEW.member_id;
        WHEN 'revoked_by' THEN target_id := NEW.revoked_by;
    END CASE;
    IF target_id IS NULL THEN
        RETURN NEW;
    END IF;
    IF column_name = 'place_id' THEN
        PERFORM 1 FROM public.places
        WHERE household_id = NEW.household_id AND id = target_id AND parent_id IS NOT NULL AND deleted_at IS NULL FOR KEY SHARE;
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
CREATE TRIGGER tasks_live_place AFTER INSERT OR UPDATE OF place_id, household_id ON public.tasks
    FOR EACH ROW EXECUTE FUNCTION public.require_live_reference('place_id', 'tasks_place_fkey');

-- Marks a place deleted, and moves what it held up one level: its tasks
-- (deleted ones too) to its parent, or to no place when the parent is Home,
-- and the places directly inside it into its own spot, in their order. False
-- when it is not a current place of the household, or is Home. A name that
-- would meet the same one there fails on places_parent_name_key.
-- Locks: the household's places, then the actor, the tasks and the place. The
-- app holds the household's tasks lock before it calls this.
-- +goose StatementBegin
CREATE FUNCTION public.remove_place(p_household uuid, p_id uuid, p_actor uuid, p_at timestamptz) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
    up uuid;
    up_is_home boolean;
    spot integer;
    first_inside integer;
    last_inside integer;
BEGIN
    IF p_household IS DISTINCT FROM NULLIF(current_setting('app.household_id', true), '')::uuid THEN
        RETURN false;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('homeganizr.places:' || p_household::text, 0));
    PERFORM 1 FROM public.members
    WHERE household_id = p_household AND id = p_actor AND deleted_at IS NULL FOR KEY SHARE;
    IF NOT FOUND THEN
        RETURN false;
    END IF;
    PERFORM id FROM public.tasks WHERE household_id = p_household AND place_id = p_id ORDER BY id FOR UPDATE;
    SELECT parent_id, position INTO up, spot FROM public.places
    WHERE household_id = p_household AND id = p_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR up IS NULL THEN
        RETURN false;
    END IF;
    SELECT parent_id IS NULL INTO STRICT up_is_home FROM public.places
    WHERE household_id = p_household AND id = up;

    UPDATE public.tasks SET place_id = CASE WHEN up_is_home THEN NULL ELSE up END
    WHERE household_id = p_household AND place_id = p_id;
    -- Marked before the places inside it move, so that one of them may have
    -- its name.
    UPDATE public.places SET deleted_at = p_at, deleted_by = p_actor
    WHERE household_id = p_household AND id = p_id;

    -- The places inside keep their distances, so none needs a rank: ranked in
    -- a join with the table itself, old statistics make PostgreSQL compare
    -- each of them with each place of the household.
    SELECT min(position), max(position) INTO first_inside, last_inside FROM public.places
    WHERE household_id = p_household AND parent_id = p_id AND deleted_at IS NULL;
    IF last_inside > first_inside THEN
        UPDATE public.places SET position = position + last_inside - first_inside, updated_at = p_at
        WHERE household_id = p_household AND parent_id = up AND deleted_at IS NULL AND position > spot;
    END IF;
    UPDATE public.places SET parent_id = up, position = spot + position - first_inside, updated_at = p_at
    WHERE household_id = p_household AND parent_id = p_id AND deleted_at IS NULL;
    RETURN true;
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.remove_place(uuid, uuid, uuid, timestamptz) FROM PUBLIC;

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
    -- The rights on rooms (00004, 00013) stay with the renamed table. A
    -- place is also put inside another; the trigger checks where.
    EXECUTE pg_catalog.format('GRANT INSERT (parent_id), UPDATE (parent_id) ON public.places TO %I', app);
    EXECUTE pg_catalog.format('GRANT EXECUTE ON FUNCTION public.remove_place(uuid, uuid, uuid, timestamptz) TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
SET LOCAL search_path = pg_catalog, pg_temp;

ALTER TABLE public.households NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.places NO FORCE ROW LEVEL SECURITY;
ALTER TABLE public.agent_tokens NO FORCE ROW LEVEL SECURITY;

-- The old schema has no level under a room: a deeper place, current or
-- deleted, would be lost, so the rollback stops. (NO FORCE above also keeps
-- writers out until it commits.)
-- +goose StatementBegin
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.places p JOIN public.places up ON up.household_id = p.household_id AND up.id = p.parent_id
        WHERE up.parent_id IS NOT NULL)
    THEN
        RAISE EXCEPTION 'places rollback would lose places deeper than a room'
            USING ERRCODE = 'object_not_in_prerequisite_state';
    END IF;
END
$$;
-- +goose StatementEnd

DROP FUNCTION public.remove_place(uuid, uuid, uuid, timestamptz);
DROP TRIGGER tasks_live_place ON public.tasks;
DROP TRIGGER places_tree ON public.places;
DROP FUNCTION public.places_hold_the_tree();
DROP INDEX public.places_parent_name_key;
DROP INDEX public.places_one_home_key;
ALTER TABLE public.places
    DROP CONSTRAINT places_parent_position_key,
    DROP CONSTRAINT places_parent_fkey,
    DROP CONSTRAINT places_home_stays,
    DROP CONSTRAINT places_not_in_itself;
DELETE FROM public.places WHERE parent_id IS NULL;

-- move_place has no old name: it stays in the lists, where the old app does
-- not know it and gives nothing for it.
UPDATE public.households SET
    agent_disabled_tools = array_replace(array_replace(array_replace(array_replace(array_replace(agent_disabled_tools,
        'list_places', 'list_rooms'), 'create_place', 'create_room'), 'rename_place', 'rename_room'),
        'delete_place', 'delete_room'), 'reorder_places', 'reorder_rooms'),
    agent_settings_version = agent_settings_version + 1
WHERE agent_disabled_tools && '{list_places,create_place,rename_place,delete_place,reorder_places}'::text[];
UPDATE public.agent_tokens SET
    tools = array_replace(array_replace(array_replace(array_replace(array_replace(tools,
        'list_places', 'list_rooms'), 'create_place', 'create_room'), 'rename_place', 'rename_room'),
        'delete_place', 'delete_room'), 'reorder_places', 'reorder_rooms')
WHERE tools && '{list_places,create_place,rename_place,delete_place,reorder_places}'::text[];

-- The column takes the rights granted on it along.
ALTER TABLE public.places DROP COLUMN parent_id;
ALTER TABLE public.agent_tokens FORCE ROW LEVEL SECURITY;
ALTER TABLE public.places FORCE ROW LEVEL SECURITY;
ALTER TABLE public.households FORCE ROW LEVEL SECURITY;

ALTER INDEX public.tasks_place_idx RENAME TO tasks_room_idx;
ALTER TABLE public.tasks RENAME CONSTRAINT tasks_place_fkey TO tasks_room_fkey;
ALTER TABLE public.tasks RENAME COLUMN place_id TO room_id;
ALTER TABLE public.places RENAME CONSTRAINT places_household_place_key TO rooms_household_room_key;
-- +goose StatementBegin
DO $$
DECLARE
    c name;
BEGIN
    FOR c IN SELECT conname FROM pg_catalog.pg_constraint
        WHERE conrelid = 'public.places'::regclass AND conname LIKE 'places\_%'
    LOOP
        EXECUTE pg_catalog.format('ALTER TABLE public.places RENAME CONSTRAINT %I TO %I', c, 'rooms_' || substr(c, 8));
    END LOOP;
END
$$;
-- +goose StatementEnd
ALTER POLICY places_live ON public.places RENAME TO rooms_live;
ALTER POLICY places_tenant ON public.places RENAME TO rooms_tenant;
ALTER TABLE public.places RENAME TO rooms;
ALTER TABLE public.rooms ADD CONSTRAINT rooms_household_position_key UNIQUE (household_id, live_position)
    DEFERRABLE INITIALLY DEFERRED;
CREATE UNIQUE INDEX rooms_household_name_key ON public.rooms (household_id, name_key) WHERE deleted_at IS NULL;

-- 00013's functions, as they were.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION public.require_live_reference() RETURNS trigger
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
CREATE TRIGGER tasks_live_room AFTER INSERT OR UPDATE OF room_id, household_id ON public.tasks
    FOR EACH ROW EXECUTE FUNCTION public.require_live_reference('room_id', 'tasks_room_fkey');
-- +goose StatementBegin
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
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.remove_room(uuid, uuid, uuid, timestamptz) FROM PUBLIC;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('GRANT EXECUTE ON FUNCTION public.remove_room(uuid, uuid, uuid, timestamptz) TO %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;
