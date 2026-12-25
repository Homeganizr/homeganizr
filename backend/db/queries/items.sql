-- Items. A deleted item is kept, marked: every query here leaves it out.

-- name: CountItems :one
SELECT count(*) FROM items WHERE deleted_at IS NULL;

-- name: ListItemsInPlace :many
-- One page, after the item whose key and id are given ('' and the zero id for
-- the first).
SELECT id, place_id, name, name_key, quantity, minimum, expires_on
FROM items
WHERE place_id = @place_id AND deleted_at IS NULL
    AND (name_key, id) > (@after_key::text, @after_id::uuid)
ORDER BY name_key, id
LIMIT @page::integer;

-- name: ListItemNames :many
-- What the search reads. It costs the same whatever is searched for.
SELECT id, place_id, name FROM items WHERE deleted_at IS NULL;

-- name: GetItem :one
SELECT * FROM items WHERE id = $1 AND deleted_at IS NULL;

-- name: CreateItem :one
INSERT INTO items (id, place_id, name, name_key, notes, quantity, minimum, expires_on, created_at, updated_at)
VALUES (@id, @place_id, @name, @name_key, @notes, @quantity, @minimum, @expires_on, @at::timestamptz, @at::timestamptz)
RETURNING *;

-- name: UpdateItem :one
UPDATE items SET name = @name, name_key = @name_key, notes = @notes, quantity = @quantity, minimum = @minimum, expires_on = @expires_on, updated_at = @updated_at
WHERE id = @id AND deleted_at IS NULL
RETURNING *;

-- name: MoveItem :one
UPDATE items SET place_id = @place_id, updated_at = @updated_at
WHERE id = @id AND deleted_at IS NULL
RETURNING *;

-- name: ChangeItemQuantity :one
-- One statement, on the quantity stored when it has the row: two changes at
-- once both count. The check on the column refuses a result out of range; an
-- item with no quantity keeps none.
UPDATE items SET quantity = quantity + @delta::integer, updated_at = @updated_at
WHERE id = @id AND deleted_at IS NULL
RETURNING *;

-- name: MarkItemDeleted :execrows
UPDATE items SET deleted_at = @at::timestamptz, deleted_by = @actor::uuid
WHERE id = @id AND deleted_at IS NULL;

-- name: UnlinkItem :exec
-- Takes a deleted item off the tasks that name it. A statement of its own,
-- after MarkItemDeleted holds the item's row: it sees the link of a task edit
-- that the deletion waited for.
UPDATE task_items SET deleted_at = @at::timestamptz, deleted_by = @actor::uuid
WHERE item_id = @item_id AND deleted_at IS NULL;

-- name: ListItemsOfTask :many
-- The items a task names, by name.
SELECT i.id, i.place_id, i.name, i.quantity, i.minimum, i.expires_on
FROM task_items l
JOIN items i ON i.id = l.item_id
JOIN tasks t ON t.id = l.task_id
WHERE l.task_id = $1 AND l.deleted_at IS NULL AND i.deleted_at IS NULL AND t.deleted_at IS NULL
ORDER BY i.name_key, i.id;

-- name: ListExpiringItems :many
-- The items that expire on a day or before it, the nearest first
-- (items_expiring_idx).
SELECT id, place_id, name, quantity, minimum, expires_on
FROM items
WHERE deleted_at IS NULL AND expires_on <= @until::date
ORDER BY expires_on, name_key, id
LIMIT @page::integer;

-- name: ListLowItems :many
-- The items with less than their minimum, by name (items_low_idx: its
-- predicate is this comparison).
SELECT id, place_id, name, quantity, minimum, expires_on
FROM items
WHERE deleted_at IS NULL AND quantity < minimum
ORDER BY name_key, id
LIMIT @page::integer;
