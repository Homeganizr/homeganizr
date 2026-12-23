-- +goose Up
-- Pictures: one for each place and each item (docs/places.md). The files are
-- in the picture storage; a row here says which file belongs to what.
--
-- What the database itself promises, whatever code writes:
--   * a picture belongs to one current place or item of its household;
--   * a file whose row is gone is written down to be erased, in the same
--     transaction, whatever removed the row: a member, a new picture, the
--     deletion of the place or the item, or that of the whole household;
--   * a file is written down before it exists, so that one whose row was never
--     made is erased too. A row without that note is refused.
SET LOCAL search_path = pg_catalog, pg_temp;

CREATE TABLE public.pictures (
    id           uuid PRIMARY KEY,
    household_id uuid NOT NULL REFERENCES public.households (id) ON DELETE CASCADE,
    place_id     uuid CONSTRAINT pictures_one_a_place UNIQUE,
    item_id      uuid CONSTRAINT pictures_one_an_item UNIQUE REFERENCES public.items (id) ON DELETE CASCADE,
    -- The name of the files in the storage: drawn at random by the server.
    storage_key  text NOT NULL CONSTRAINT pictures_own_files UNIQUE CHECK (storage_key ~ '^[0-9a-f]{32}$'),
    -- The size of the large copy, in pixels.
    width        integer NOT NULL CHECK (width BETWEEN 1 AND 1600),
    height       integer NOT NULL CHECK (height BETWEEN 1 AND 1600),
    created_at   timestamptz NOT NULL,
    CONSTRAINT pictures_of_one_thing CHECK (num_nonnulls(place_id, item_id) = 1),
    CONSTRAINT pictures_place_fkey FOREIGN KEY (household_id, place_id) REFERENCES public.places (household_id, id) ON DELETE CASCADE
);
-- The household's pictures, counted when one is added, and those of its places.
CREATE INDEX pictures_household_idx ON public.pictures (household_id, place_id);

ALTER TABLE public.pictures ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
CREATE POLICY pictures_tenant ON public.pictures
    USING (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid)
    WITH CHECK (household_id = NULLIF(current_setting('app.household_id', true), '')::uuid);
-- For the functions below, which run as the owner, also when no household is
-- set: nothing that deletes a place or an item may leave its picture.
CREATE POLICY pictures_owner_read ON public.pictures FOR SELECT TO CURRENT_USER USING (true);
CREATE POLICY pictures_owner_delete ON public.pictures FOR DELETE TO CURRENT_USER USING (true);

-- The files to erase. It names no household on purpose: it must outlive the
-- household its files came from, and holds nothing about it. The application
-- has no right on it but through the functions below.
CREATE TABLE public.picture_erasures (
    storage_key text PRIMARY KEY CHECK (storage_key ~ '^[0-9a-f]{32}$'),
    -- When to erase the files, or try again. '-infinity': now.
    due_at      timestamptz NOT NULL,
    -- True from the first try on: no picture can take these files any more.
    erasing     boolean NOT NULL DEFAULT false,
    attempts    integer NOT NULL DEFAULT 0
);
CREATE INDEX picture_erasures_due_idx ON public.picture_erasures (due_at);
ALTER TABLE public.picture_erasures ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
CREATE POLICY picture_erasures_owner ON public.picture_erasures TO CURRENT_USER USING (true) WITH CHECK (true);

-- Runs as the writer, under row-level security: a place or an item of another
-- household is not found. The lock makes a deletion that runs at the same time
-- wait, and it then finds the picture; or makes this wait, and find nothing.
-- +goose StatementBegin
CREATE FUNCTION public.picture_of_a_current_thing() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF NEW.place_id IS NOT NULL THEN
        PERFORM 1 FROM public.places
        WHERE household_id = NEW.household_id AND id = NEW.place_id AND deleted_at IS NULL FOR SHARE;
    ELSE
        PERFORM 1 FROM public.items
        WHERE household_id = NEW.household_id AND id = NEW.item_id AND deleted_at IS NULL FOR SHARE;
    END IF;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'a picture belongs to a current place or item of the household'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'pictures', CONSTRAINT = 'pictures_current_thing';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.picture_of_a_current_thing() FROM PUBLIC;
CREATE TRIGGER pictures_current_thing BEFORE INSERT OR UPDATE ON public.pictures
    FOR EACH ROW EXECUTE FUNCTION public.picture_of_a_current_thing();

-- A picture takes its files off the list, where plan_picture put them. Files
-- that are not on it, or that are being erased, make no picture.
-- +goose StatementBegin
CREATE FUNCTION public.picture_takes_its_files() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    DELETE FROM public.picture_erasures WHERE storage_key = NEW.storage_key AND NOT erasing;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'the files of a picture are planned before they are used'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'pictures', CONSTRAINT = 'pictures_planned_files';
    END IF;
    RETURN NULL;
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.picture_takes_its_files() FROM PUBLIC;
CREATE TRIGGER pictures_planned_files AFTER INSERT ON public.pictures
    FOR EACH ROW EXECUTE FUNCTION public.picture_takes_its_files();

-- +goose StatementBegin
CREATE FUNCTION public.picture_leaves_its_files() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    INSERT INTO public.picture_erasures (storage_key, due_at) VALUES (OLD.storage_key, '-infinity');
    RETURN NULL;
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.picture_leaves_its_files() FROM PUBLIC;
CREATE TRIGGER pictures_files_to_erase AFTER DELETE ON public.pictures
    FOR EACH ROW EXECUTE FUNCTION public.picture_leaves_its_files();

-- Deleting a place or an item keeps its row and marks it. Its picture goes.
-- +goose StatementBegin
CREATE FUNCTION public.picture_goes_with_its_thing() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF TG_TABLE_NAME = 'places' THEN
        DELETE FROM public.pictures WHERE place_id = NEW.id;
    ELSE
        DELETE FROM public.pictures WHERE item_id = NEW.id;
    END IF;
    RETURN NULL;
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.picture_goes_with_its_thing() FROM PUBLIC;
CREATE TRIGGER places_deleted_picture AFTER UPDATE OF deleted_at ON public.places
    FOR EACH ROW WHEN (NEW.deleted_at IS NOT NULL) EXECUTE FUNCTION public.picture_goes_with_its_thing();
CREATE TRIGGER items_deleted_picture AFTER UPDATE OF deleted_at ON public.items
    FOR EACH ROW WHEN (NEW.deleted_at IS NOT NULL) EXECUTE FUNCTION public.picture_goes_with_its_thing();

-- Writes down files about to be made, to be erased at p_due unless a picture
-- takes them before. Refused for the files of a picture.
-- +goose StatementBegin
CREATE FUNCTION public.plan_picture(p_key text, p_due timestamptz) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.pictures WHERE storage_key = p_key) THEN
        RAISE EXCEPTION 'these files belong to a picture' USING ERRCODE = 'unique_violation', CONSTRAINT = 'pictures_own_files';
    END IF;
    INSERT INTO public.picture_erasures (storage_key, due_at) VALUES (p_key, p_due);
END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.plan_picture(text, timestamptz) FROM PUBLIC;

-- The picture will not be made: its files are to be erased at p_due. Nothing
-- happens for files that are not on the list, such as those of a picture.
-- +goose StatementBegin
CREATE FUNCTION public.abandon_picture(p_key text, p_due timestamptz) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
    UPDATE public.picture_erasures SET due_at = p_due WHERE storage_key = p_key AND NOT erasing;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.abandon_picture(text, timestamptz) FROM PUBLIC;

-- Takes files to erase, at most p_most, and sets when to try again should the
-- caller not finish: after one minute, then twice as long each time, up to
-- about four hours. Two servers that ask at once take different ones; another
-- may take the same ones after that time, which is harmless: files are erased
-- once or twice alike.
-- The keys are chosen first, in an array: as a subquery of IN the planner may
-- run the choice again for every row, and take far more than p_most.
-- +goose StatementBegin
CREATE FUNCTION public.take_picture_erasures(p_at timestamptz, p_most integer) RETURNS SETOF text
    LANGUAGE sql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
    UPDATE public.picture_erasures SET erasing = true, attempts = least(attempts + 1, 1000),
        due_at = p_at + make_interval(mins => (2 ^ least(attempts, 8))::integer)
    WHERE storage_key = ANY (ARRAY(
        SELECT storage_key FROM public.picture_erasures WHERE due_at <= p_at
        ORDER BY due_at, storage_key LIMIT least(greatest(p_most, 0), 1000) FOR UPDATE SKIP LOCKED))
    RETURNING storage_key;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.take_picture_erasures(timestamptz, integer) FROM PUBLIC;

-- The files are gone from the storage.
-- +goose StatementBegin
CREATE FUNCTION public.picture_erased(p_key text) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
    DELETE FROM public.picture_erasures WHERE storage_key = p_key AND erasing;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION public.picture_erased(text) FROM PUBLIC;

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
    -- A picture never changes: a new one replaces it.
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT (id, household_id, place_id, item_id, storage_key, width, height, created_at), DELETE ON public.pictures TO %I', app);
    EXECUTE pg_catalog.format('GRANT EXECUTE ON FUNCTION public.plan_picture(text, timestamptz), public.abandon_picture(text, timestamptz), '
        'public.take_picture_erasures(timestamptz, integer), public.picture_erased(text) TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- Without these tables nothing knows which files to erase: the pictures must
-- be removed first, and their files erased, while the application runs.
SET LOCAL search_path = pg_catalog, pg_temp;

-- First, as a statement of its own: the check below then sees every picture
-- that was being added, and none can be added after it. The items come first, as
-- in most of what the application does with both.
LOCK TABLE public.items, public.places, public.pictures, public.picture_erasures IN ACCESS EXCLUSIVE MODE;

-- +goose StatementBegin
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.pictures) OR EXISTS (SELECT 1 FROM public.picture_erasures) THEN
        RAISE EXCEPTION 'pictures are stored, or their files are still to be erased: remove them with the application first'
            USING ERRCODE = 'object_not_in_prerequisite_state';
    END IF;
END
$$;
-- +goose StatementEnd
DROP FUNCTION public.picture_erased(text);
DROP FUNCTION public.take_picture_erasures(timestamptz, integer);
DROP FUNCTION public.abandon_picture(text, timestamptz);
DROP FUNCTION public.plan_picture(text, timestamptz);
DROP TRIGGER items_deleted_picture ON public.items;
DROP TRIGGER places_deleted_picture ON public.places;
DROP FUNCTION public.picture_goes_with_its_thing();
DROP TABLE public.picture_erasures;
DROP TABLE public.pictures;
DROP FUNCTION public.picture_leaves_its_files();
DROP FUNCTION public.picture_takes_its_files();
DROP FUNCTION public.picture_of_a_current_thing();

SET LOCAL search_path TO DEFAULT;
