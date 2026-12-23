-- Items (00028_items.sql). These run only inside the transactor's household
-- transaction. Each one names the household itself (the repository passes the
-- transaction's household, never a value from a service), and row-level
-- security enforces the same rule a second time.

-- name: CountItems :one
SELECT count(*) FROM items WHERE household_id = $1 AND deleted_at IS NULL;

-- name: ListItemsInPlace :many
-- One page, after the item whose key and id are given ('' and the zero id for
-- the first). The first comparison starts the index at the key, which
-- row-level security forbids to a comparison of the two together.
SELECT id, place_id, name, name_key, quantity, minimum, expires_on
FROM items
WHERE household_id = @household_id AND place_id = @place_id AND deleted_at IS NULL
    AND name_key >= @after_key::text AND (name_key > @after_key::text OR id > @after_id::uuid)
ORDER BY name_key, id
LIMIT @page::integer;

-- name: ListItemNames :many
-- What the search reads. It costs the same whatever is searched for.
SELECT id, place_id, name FROM items WHERE household_id = $1 AND deleted_at IS NULL;

-- name: GetItem :one
SELECT * FROM items WHERE household_id = $1 AND id = $2 AND deleted_at IS NULL;

-- name: CreateItem :one
INSERT INTO items (id, household_id, place_id, name, name_key, notes, quantity, minimum, expires_on, created_at, updated_at)
VALUES (@id, @household_id, @place_id, @name, @name_key, @notes, @quantity, @minimum, @expires_on, @at::timestamptz, @at::timestamptz)
RETURNING *;

-- name: UpdateItem :one
UPDATE items SET name = @name, name_key = @name_key, notes = @notes, quantity = @quantity, minimum = @minimum, expires_on = @expires_on, updated_at = @updated_at
WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL
RETURNING *;

-- name: MoveItem :one
UPDATE items SET place_id = @place_id, updated_at = @updated_at
WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL
RETURNING *;

-- name: ChangeItemQuantity :one
-- One statement, on the quantity stored when it has the row: two changes at
-- once both count. The check on the column refuses a result out of range; an
-- item with no quantity keeps none.
UPDATE items SET quantity = quantity + @delta::integer, updated_at = @updated_at
WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL
RETURNING *;

-- name: DeleteItem :one
SELECT public.remove_item(@household_id::uuid, @id::uuid, @actor::uuid, @at::timestamptz)::boolean AS removed;

-- name: ListExpiringItems :many
-- The household's items that expire on a day or before it, the nearest first
-- (items_expiring_idx, 00029).
SELECT id, place_id, name, quantity, minimum, expires_on
FROM items
WHERE household_id = @household_id AND deleted_at IS NULL AND expires_on <= @until::date
ORDER BY expires_on, name_key, id
LIMIT @page::integer;

-- name: ListLowItems :many
-- The household's items with less than their minimum, by name
-- (items_low_idx, 00029: its predicate is this comparison).
SELECT id, place_id, name, quantity, minimum, expires_on
FROM items
WHERE household_id = $1 AND deleted_at IS NULL AND quantity < minimum
ORDER BY name_key, id
LIMIT @page::integer;
