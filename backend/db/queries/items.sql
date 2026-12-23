-- Items (00028_items.sql). These run only inside the transactor's household
-- transaction. Each one names the household itself (the repository passes the
-- transaction's household, never a value from a service), and row-level
-- security enforces the same rule a second time.

-- name: CountItems :one
SELECT count(*) FROM items WHERE household_id = $1 AND deleted_at IS NULL;

-- name: ListItemsInPlace :many
-- In no order: the service sorts them by name.
SELECT id, place_id, name, quantity, minimum, expires_on
FROM items
WHERE household_id = $1 AND place_id = $2 AND deleted_at IS NULL;

-- name: ListItemNames :many
-- What the search reads. It costs the same whatever is searched for.
SELECT id, place_id, name FROM items WHERE household_id = $1 AND deleted_at IS NULL;

-- name: GetItem :one
SELECT * FROM items WHERE household_id = $1 AND id = $2 AND deleted_at IS NULL;

-- name: CreateItem :one
INSERT INTO items (id, household_id, place_id, name, notes, quantity, minimum, expires_on, created_at, updated_at)
VALUES (@id, @household_id, @place_id, @name, @notes, @quantity, @minimum, @expires_on, @at::timestamptz, @at::timestamptz)
RETURNING *;

-- name: UpdateItem :one
UPDATE items SET name = @name, notes = @notes, quantity = @quantity, minimum = @minimum, expires_on = @expires_on, updated_at = @updated_at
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
