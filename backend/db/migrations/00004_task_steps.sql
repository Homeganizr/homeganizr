-- +goose Up
-- The steps of a task: short lines of text, in the order the member chose.
-- One taken away is kept, marked: by an edit of the task, or because the task
-- was deleted.
CREATE TABLE task_steps (
    id         uuid PRIMARY KEY,
    task_id    uuid NOT NULL REFERENCES tasks (id),
    text       text NOT NULL CHECK (char_length(text) BETWEEN 1 AND 120),
    position   integer NOT NULL CHECK (position >= 0),
    created_at timestamptz NOT NULL,
    deleted_at timestamptz CHECK (isfinite(deleted_at)),
    -- Empty again when that member is removed, as for a task.
    deleted_by uuid REFERENCES members (id),
    CONSTRAINT task_steps_task_step_key UNIQUE (task_id, id),
    CONSTRAINT task_steps_deleted_by_shape CHECK (deleted_at IS NOT NULL OR deleted_by IS NULL)
);
CREATE INDEX task_steps_current_idx ON task_steps (task_id, position) WHERE deleted_at IS NULL;
CREATE INDEX task_steps_deleted_by_idx ON task_steps (deleted_by) WHERE deleted_by IS NOT NULL;

CREATE TRIGGER task_steps_live_deleter AFTER INSERT OR UPDATE OF deleted_by ON task_steps
    FOR EACH ROW WHEN (NEW.deleted_by IS NOT NULL) EXECUTE FUNCTION require_live_member('deleted_by');

-- A current step is one of a current task. The task is held FOR SHARE: its
-- deletion only updates its row, which KEY SHARE would let through.
-- +goose StatementBegin
CREATE FUNCTION task_steps_of_a_current_task() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM tasks WHERE id = NEW.task_id AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'only a current task has steps'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'task_steps', CONSTRAINT = 'task_steps_task_id_fkey';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER task_steps_current_task AFTER INSERT OR UPDATE OF task_id, deleted_at ON task_steps
    FOR EACH ROW WHEN (NEW.deleted_at IS NULL) EXECUTE FUNCTION task_steps_of_a_current_task();

-- The steps ticked for one occurrence of their task. Another occurrence has
-- its own: it starts with none. The ticks of an occurrence that ended stay in
-- the database only, for the undo that opens it again: the app never shows
-- them. An undo also removes the occurrence that followed, with its ticks.
CREATE TABLE step_ticks (
    occurrence_id uuid NOT NULL,
    step_id       uuid NOT NULL,
    task_id       uuid NOT NULL,
    created_at    timestamptz NOT NULL,
    PRIMARY KEY (occurrence_id, step_id),
    CONSTRAINT step_ticks_occurrence_fkey FOREIGN KEY (task_id, occurrence_id) REFERENCES occurrences (task_id, id) ON DELETE CASCADE,
    CONSTRAINT step_ticks_step_fkey FOREIGN KEY (task_id, step_id) REFERENCES task_steps (task_id, id)
);

-- A new tick is of a current step, for an open occurrence. Both rows are held
-- FOR SHARE: what would end either of them only updates its row.
-- +goose StatementBegin
CREATE FUNCTION step_ticks_on_an_open_occurrence() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM occurrences WHERE id = NEW.occurrence_id AND state = 'open' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'only an open occurrence takes a tick'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'step_ticks', CONSTRAINT = 'step_ticks_occurrence_fkey';
    END IF;
    PERFORM 1 FROM task_steps WHERE id = NEW.step_id AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'only a current step is ticked'
            USING ERRCODE = 'foreign_key_violation', TABLE = 'step_ticks', CONSTRAINT = 'step_ticks_step_fkey';
    END IF;
    RETURN NEW;
END
$$;
-- +goose StatementEnd
CREATE TRIGGER step_ticks_open_occurrence AFTER INSERT OR UPDATE ON step_ticks
    FOR EACH ROW EXECUTE FUNCTION step_ticks_on_an_open_occurrence();

-- A step is only ever marked as deleted: the application role cannot delete
-- it. A tick is there or not: it is never changed.
-- +goose StatementBegin
DO $$
DECLARE
    app text := current_setting('homeganizr.app_role');
BEGIN
    IF app = CURRENT_USER THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    EXECUTE format('GRANT SELECT, INSERT, UPDATE ON task_steps TO %I', app);
    EXECUTE format('GRANT SELECT, INSERT, DELETE ON step_ticks TO %I', app);
END
$$;
-- +goose StatementEnd

-- +goose Down
DROP TABLE step_ticks, task_steps;
DROP FUNCTION step_ticks_on_an_open_occurrence;
DROP FUNCTION task_steps_of_a_current_task;
