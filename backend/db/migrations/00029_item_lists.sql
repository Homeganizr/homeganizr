-- +goose Up
-- The two lists of the whole household's items (docs/places.md): what expires
-- soon and what is running low. Each index holds only the items that can be on
-- its list, in the list's order, so that a read stops at the number of rows it
-- returns however many items the household has.
CREATE INDEX items_expiring_idx ON public.items (household_id, expires_on, name_key, id)
    WHERE deleted_at IS NULL AND expires_on IS NOT NULL;
CREATE INDEX items_low_idx ON public.items (household_id, name_key, id)
    WHERE deleted_at IS NULL AND quantity < minimum;

-- +goose Down
DROP INDEX public.items_low_idx;
DROP INDEX public.items_expiring_idx;
