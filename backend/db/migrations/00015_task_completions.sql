-- +goose NO TRANSACTION
-- +goose Up
-- Task editor history can stop after the newest three completions. Build
-- without blocking writes to the existing occurrences table.
-- A failed concurrent build can leave an invalid index behind.
DROP INDEX CONCURRENTLY IF EXISTS public.occurrences_task_completions_idx;
CREATE INDEX CONCURRENTLY occurrences_task_completions_idx
    ON public.occurrences (household_id, task_id, acted_at DESC, id DESC)
    WHERE state = 'done';

-- +goose Down
DROP INDEX CONCURRENTLY IF EXISTS public.occurrences_task_completions_idx;
