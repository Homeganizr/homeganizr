-- +goose Up
-- The places a task is done at, in the order the member chose. They replace
-- the one place of a task (tasks.place_id). A link taken away is kept,
-- marked: by an edit of the task, or because the task or the place was
-- deleted.
CREATE TABLE task_places (
    id         uuid PRIMARY KEY,
    task_id    uuid NOT NULL REFERENCES tasks (id),
    place_id   uuid NOT NULL REFERENCES places (id),
    position   integer NOT NULL CHECK (position >= 0),
    created_at timestamptz NOT NULL,
    deleted_at timestamptz CHECK (isfinite(deleted_at)),
    -- Empty again when that member is removed, as for a task.
    deleted_by uuid REFERENCES members (id),
    CONSTRAINT task_places_deleted_by_shape CHECK (deleted_at IS NOT NULL OR deleted_by IS NULL)
);

-- Every task keeps its place. The link of a deleted task is marked with the
-- task, as if both had been deleted together.
INSERT INTO task_places (id, task_id, place_id, position, created_at, deleted_at, deleted_by)
SELECT gen_random_uuid(), id, place_id, 0, created_at, deleted_at, deleted_by
FROM tasks WHERE place_id IS NOT NULL;

CREATE UNIQUE INDEX task_places_current_key ON task_places (task_id, place_id) WHERE deleted_at IS NULL;
CREATE INDEX task_places_place_idx ON task_places (place_id) WHERE deleted_at IS NULL;
CREATE INDEX task_places_deleted_by_idx ON task_places (deleted_by) WHERE deleted_by IS NOT NULL;

CREATE TRIGGER task_places_live_deleter AFTER INSERT OR UPDATE OF deleted_by ON task_places
    FOR EACH ROW WHEN (NEW.deleted_by IS NOT NULL) EXECUTE FUNCTION require_live_member('deleted_by');

-- A current link is between a current task and a current place that is not
-- Home. The task is held FOR SHARE: its deletion only updates its row, which
-- KEY SHARE would let through. The place is held FOR KEY SHARE: its deletion
-- takes the row FOR UPDATE first, and a rename or a new order, which only
-- update it, need not wait.
-- +goose StatementBegin
CREATE FUNCTION task_places_between_current_rows() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM tasks WHERE id = NEW.task_id AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'only a current task is at a place'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'task_places', CONSTRAINT = 'task_places_task_id_fkey';
    END IF;
    PERFORM 1 FROM places WHERE id = NEW.place_id AND parent_id IS NOT NULL AND deleted_at IS NULL FOR KEY SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'a task is at current places that are not Home'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'task_places', CONSTRAINT = 'task_places_place_id_fkey';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER task_places_current_rows AFTER INSERT OR UPDATE OF task_id, place_id, deleted_at ON task_places
    FOR EACH ROW WHEN (NEW.deleted_at IS NULL) EXECUTE FUNCTION task_places_between_current_rows();

DROP TRIGGER tasks_current_place ON tasks;
DROP FUNCTION tasks_at_a_current_place;
ALTER TABLE tasks DROP COLUMN place_id; -- and tasks_place_idx with it

-- A link is only ever marked as deleted: the application role cannot delete it.
-- +goose StatementBegin
DO $$
DECLARE
    app text := current_setting('homeganizr.app_role');
BEGIN
    IF app = CURRENT_USER THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    EXECUTE format('GRANT SELECT, INSERT, UPDATE ON task_places TO %I', app);
END
$$;
-- +goose StatementEnd

-- +goose Down
-- A task goes back to one place: the first of those it is at, and a deleted task to the first that it was at when it was
-- deleted, whose link has the time of that deletion.
ALTER TABLE tasks ADD COLUMN place_id uuid REFERENCES places (id);
UPDATE tasks SET place_id = one.place_id
FROM (SELECT DISTINCT ON (l.task_id) l.task_id, l.place_id FROM task_places l
    JOIN tasks t ON t.id = l.task_id AND t.deleted_at IS NOT DISTINCT FROM l.deleted_at
    ORDER BY l.task_id, l.position, l.id) one
WHERE one.task_id = tasks.id;
CREATE INDEX tasks_place_idx ON tasks (place_id) WHERE place_id IS NOT NULL;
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
DROP TABLE task_places;
DROP FUNCTION task_places_between_current_rows;
