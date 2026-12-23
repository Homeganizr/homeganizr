-- +goose Up
-- Items: the things a household owns, each kept in one place (docs/places.md).
--
-- What the database itself refuses, whatever code writes:
--   * an item without a place, or in one that is deleted or of another
--     household (items_current_place). The place is locked by the check, so a
--     deletion of the place that runs at the same time either moves the item
--     up with the others or makes the item's change fail;
--   * a quantity or a minimum outside 0..9999;
--   * a deletion by anything but remove_item, which keeps the row.
SET LOCAL search_path = pg_catalog, pg_temp;

CREATE TABLE public.items (
    id           uuid PRIMARY KEY,
    household_id uuid NOT NULL REFERENCES public.households (id) ON DELETE CASCADE,
    place_id     uuid NOT NULL,
    -- As cleaned by the server. Kept in the row whatever its length (MAIN):
    -- the search and the list of a place read the names of many rows.
    name         text STORAGE MAIN NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
    notes        text NOT NULL DEFAULT '' CHECK (char_length(notes) <= 2000),
    -- NULL: not counted.
    quantity     integer CONSTRAINT items_quantity_range CHECK (quantity BETWEEN 0 AND 9999),
    -- NULL: no quantity to keep at least.
    minimum      integer CHECK (minimum BETWEEN 0 AND 9999),
    -- A day in the household's time zone. NULL: none.
    expires_on   date CHECK (expires_on BETWEEN '1900-01-01' AND '9999-12-31'),
    created_at   timestamptz NOT NULL,
    updated_at   timestamptz NOT NULL,
    deleted_at   timestamptz,
    deleted_by   uuid,
    CONSTRAINT items_place_fkey FOREIGN KEY (household_id, place_id) REFERENCES public.places (household_id, id),
    CONSTRAINT items_deletion_shape CHECK ((deleted_at IS NULL) = (deleted_by IS NULL)),
    CONSTRAINT items_deleted_by_fkey FOREIGN KEY (household_id, deleted_by) REFERENCES public.members (household_id, id)
)
-- Long notes are stored apart, so that reading the names does not read past
-- them.
WITH (toast_tuple_target = 128);
-- No statement looks for or orders by a name, so its statistics would serve
-- nothing, and to make them sorts names, which is very slow for hostile ones.
ALTER TABLE public.items ALTER COLUMN name SET STATISTICS 0;

-- The items of a place, and all the items of the household (counted when one
-- is added, read by the search). There is no index on names: the policies
-- below would keep PostgreSQL from using a trigram one, and the search is
-- made on the household's names in the server.
CREATE INDEX items_household_place_idx ON public.items (household_id, place_id);

ALTER TABLE public.items ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
CREATE POLICY items_tenant ON public.items
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid)
    WITH CHECK (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);

-- Runs as the writer, under row-level security: a place of another household
-- is not found. Home is a place like any other here.
-- +goose StatementBegin
CREATE FUNCTION public.items_in_a_current_place() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    PERFORM 1 FROM public.places
    WHERE household_id = NEW.household_id AND id = NEW.place_id AND deleted_at IS NULL FOR KEY SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'an item is kept in a current place of the household'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'items', CONSTRAINT = 'items_place_fkey';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.items_in_a_current_place() FROM PUBLIC;
CREATE TRIGGER items_current_place BEFORE INSERT OR UPDATE OF place_id, household_id ON public.items
    FOR EACH ROW EXECUTE FUNCTION public.items_in_a_current_place();

-- Marks an item deleted. False when it is not a current item of the
-- household, or the actor is not a current member of it.
-- +goose StatementBegin
CREATE FUNCTION public.remove_item(p_household uuid, p_id uuid, p_actor uuid, p_at timestamptz) RETURNS boolean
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
    UPDATE public.items SET deleted_at = p_at, deleted_by = p_actor
    WHERE household_id = p_household AND id = p_id AND deleted_at IS NULL;
    RETURN FOUND;
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.remove_item(uuid, uuid, uuid, timestamptz) FROM PUBLIC;

-- 00027's removal of a place, which now also moves its items (deleted ones
-- too, so that none stays behind) to the place that held it, Home included.
-- Locks: as in 00027, then the items. A change to an item takes the
-- household's lock on its places first, like this one.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION public.remove_place(p_household uuid, p_id uuid, p_actor uuid, p_at timestamptz) RETURNS boolean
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
    UPDATE public.items SET place_id = up, updated_at = p_at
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
    -- The application sees only current items, and deletes one only through
    -- remove_item.
    EXECUTE pg_catalog.format('CREATE POLICY items_live ON public.items AS RESTRICTIVE TO %I USING (deleted_at IS NULL)', app);
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT (id, household_id, place_id, name, notes, quantity, minimum, expires_on, created_at, updated_at), '
        'UPDATE (place_id, name, notes, quantity, minimum, expires_on, updated_at) ON public.items TO %I', app);
    EXECUTE pg_catalog.format('GRANT EXECUTE ON FUNCTION public.remove_item(uuid, uuid, uuid, timestamptz) TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- The items are lost: the schema before this one has nowhere to keep them.
SET LOCAL search_path = pg_catalog, pg_temp;

-- 00027's function, as it was. Its rights stay.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION public.remove_place(p_household uuid, p_id uuid, p_actor uuid, p_at timestamptz) RETURNS boolean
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
DROP FUNCTION public.remove_item(uuid, uuid, uuid, timestamptz);
DROP TABLE public.items;
DROP FUNCTION public.items_in_a_current_place();

SET LOCAL search_path TO DEFAULT;
