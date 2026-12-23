-- +goose NO TRANSACTION
-- +goose Up
-- The two lists of the whole household's items (docs/places.md): what expires
-- soon and what is running low. Each index holds only the items that can be on
-- its list, in the list's order, so that a read stops at the number of rows it
-- returns however many items the household has.
--
-- The table may hold many rows: built concurrently, so writes to the items are
-- not blocked, and each is dropped first if it exists, because a concurrent
-- build that failed leaves an invalid index behind and this lets the migration
-- run again.
--
-- quantity, minimum and expires_on are now in an index or its predicate, so a
-- change of one, a change of quantity included, is no longer a heap-only
-- update. This is accepted.
DROP INDEX CONCURRENTLY IF EXISTS public.items_expiring_idx;
CREATE INDEX CONCURRENTLY items_expiring_idx ON public.items (household_id, expires_on, name_key, id)
    WHERE deleted_at IS NULL AND expires_on IS NOT NULL;

DROP INDEX CONCURRENTLY IF EXISTS public.items_low_idx;
CREATE INDEX CONCURRENTLY items_low_idx ON public.items (household_id, name_key, id)
    WHERE deleted_at IS NULL AND quantity < minimum;

-- +goose Down
DROP INDEX CONCURRENTLY IF EXISTS public.items_low_idx;
DROP INDEX CONCURRENTLY IF EXISTS public.items_expiring_idx;
