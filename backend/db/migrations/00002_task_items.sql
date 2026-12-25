-- +goose Up
-- Release 0.0.2 made all of this in its first migration, which 0.0.1 had
-- without it: a database at version 1 may already have everything below.
-- Every statement therefore accepts what is there.

-- The items a task names. A link taken away is kept, marked: by an edit of
-- the task, or because the task or the item was deleted.
CREATE TABLE IF NOT EXISTS task_items (
    id         uuid PRIMARY KEY,
    task_id    uuid NOT NULL REFERENCES tasks (id),
    item_id    uuid NOT NULL REFERENCES items (id),
    created_at timestamptz NOT NULL,
    deleted_at timestamptz CHECK (isfinite(deleted_at)),
    -- Empty again when that member is removed, as for a task.
    deleted_by uuid REFERENCES members (id),
    CONSTRAINT task_items_deleted_by_shape CHECK (deleted_at IS NOT NULL OR deleted_by IS NULL)
);
CREATE UNIQUE INDEX IF NOT EXISTS task_items_current_key ON task_items (task_id, item_id) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS task_items_item_idx ON task_items (item_id) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS task_items_deleted_by_idx ON task_items (deleted_by) WHERE deleted_by IS NOT NULL;

CREATE OR REPLACE TRIGGER task_items_live_deleter AFTER INSERT OR UPDATE OF deleted_by ON task_items
    FOR EACH ROW WHEN (NEW.deleted_by IS NOT NULL) EXECUTE FUNCTION require_live_member('deleted_by');

-- A current link is between a current task and a current item. Both rows are
-- held FOR SHARE: a deletion only updates its row, which KEY SHARE would let
-- through.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION task_items_between_current_rows() RETURNS trigger LANGUAGE plpgsql AS $$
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
CREATE OR REPLACE TRIGGER task_items_current_rows AFTER INSERT OR UPDATE OF task_id, item_id, deleted_at ON task_items
    FOR EACH ROW WHEN (NEW.deleted_at IS NULL) EXECUTE FUNCTION task_items_between_current_rows();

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
    EXECUTE format('GRANT SELECT, INSERT, UPDATE ON task_items TO %I', app);
END
$$;
-- +goose StatementEnd

-- +goose Down
DROP TABLE task_items;
DROP FUNCTION task_items_between_current_rows;
