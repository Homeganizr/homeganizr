-- The tree of places. A deleted place is kept, marked: every query here leaves
-- it out.

-- name: LockPlaces :exec
-- Serialises the changes to the tree of places until the transaction ends, so
-- that its shape, its names, its size and its order are read and written
-- without another change in between. The check in the database takes the same
-- lock (places_hold_the_tree).
SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.places', 0));

-- name: GetLockTimeout :one
-- The wait the transaction has now (0 is none), to put it back once the
-- lock is held.
SELECT current_setting('lock_timeout')::text;

-- name: SetLockTimeout :exec
-- Local to the transaction. Bounds how long it waits for any lock, so that
-- a request queued behind others gives up instead of holding a connection;
-- the repository sets it only around an advisory lock.
SELECT set_config('lock_timeout', @wait::text, true);

-- name: ListPlaces :many
-- Every current place, the places of one parent in their order. The service
-- puts the tree together.
SELECT *
FROM places
WHERE deleted_at IS NULL
ORDER BY position, id;

-- name: PlaceTree :many
-- What finds the room of any place: every current place and what holds it.
-- Read whole and walked in Go: PostgreSQL cannot estimate a recursion over
-- all places, and plans the queries it is part of badly.
SELECT id, parent_id, name
FROM places
WHERE deleted_at IS NULL;

-- name: CreateHome :one
INSERT INTO places (id, name, name_key, position, created_at, updated_at)
VALUES (@id::uuid, @name::text, @name_key::text, 0, @at::timestamptz, @at::timestamptz)
RETURNING *;

-- name: CreatePlace :one
-- Placed after every place of its parent.
INSERT INTO places (id, parent_id, name, name_key, position, created_at, updated_at)
SELECT @id::uuid, @parent_id::uuid, @name::text, @name_key::text, COALESCE(MAX(position) + 1, 0), @at::timestamptz, @at::timestamptz
FROM places
WHERE parent_id = @parent_id::uuid AND deleted_at IS NULL
RETURNING *;

-- name: RenamePlace :one
UPDATE places SET name = @name, name_key = @name_key, updated_at = @at::timestamptz
WHERE id = @id AND deleted_at IS NULL
RETURNING *;

-- name: MovePlace :one
-- Placed after every place of its new parent.
UPDATE places SET parent_id = @parent_id::uuid, updated_at = @at::timestamptz,
    position = (SELECT COALESCE(MAX(s.position) + 1, 0) FROM places s
        WHERE s.parent_id = @parent_id::uuid AND s.deleted_at IS NULL)
WHERE places.id = @id::uuid AND places.deleted_at IS NULL
RETURNING *;

-- What follows deletes a place and moves what it held up one level, in this
-- order (PlaceRepository.Delete).

-- name: LockTasksAtPlace :many
-- Deleted tasks too: they leave the place with the others.
SELECT id FROM tasks WHERE place_id = @place_id::uuid ORDER BY id FOR UPDATE;

-- name: GetPlaceToDelete :one
-- The place, held until the transaction ends, with the place that holds it
-- and whether that one is Home. No row for Home.
SELECT up.id AS parent_id, p.position, (up.parent_id IS NULL)::boolean AS under_home
FROM places p JOIN places up ON up.id = p.parent_id AND up.deleted_at IS NULL
WHERE p.id = $1 AND p.deleted_at IS NULL
FOR UPDATE OF p;

-- name: MoveTasksOfPlace :exec
UPDATE tasks SET place_id = sqlc.narg(new_place_id)::uuid WHERE place_id = @place_id::uuid;

-- name: MoveItemsOfPlace :exec
UPDATE items SET place_id = @new_place_id::uuid, updated_at = @at::timestamptz
WHERE place_id = @place_id::uuid AND deleted_at IS NULL;

-- name: MarkPlaceDeleted :exec
UPDATE places SET deleted_at = @at::timestamptz, deleted_by = @actor::uuid
WHERE id = @id AND deleted_at IS NULL;

-- name: PositionsInside :one
-- The first and the last position of the places inside a place; 0 and 0 when
-- there is none.
SELECT COALESCE(min(position), 0)::integer AS first, COALESCE(max(position), 0)::integer AS last
FROM places WHERE parent_id = @parent_id::uuid AND deleted_at IS NULL;

-- name: MakeRoomForPlaces :exec
-- Moves the places of a parent that come after a position further by that many.
UPDATE places SET position = position + @by::integer, updated_at = @at::timestamptz
WHERE parent_id = @parent_id::uuid AND deleted_at IS NULL AND position > @after::integer;

-- name: MovePlacesUp :exec
-- The places inside a deleted place go to the place that held it, in their
-- order: each position grows by the number given.
UPDATE places SET parent_id = @new_parent_id::uuid, position = position + @by::integer, updated_at = @at::timestamptz
WHERE parent_id = @parent_id::uuid AND deleted_at IS NULL;

-- name: ReorderPlaces :exec
-- Gives each listed place of the parent its position in the list (from 0);
-- one that is already there is left alone. The unique position of a place is
-- checked when the transaction ends.
UPDATE places SET position = o.spot, updated_at = @at::timestamptz
FROM (SELECT u.id, (u.ord - 1)::int AS spot FROM unnest(@ids::uuid[]) WITH ORDINALITY AS u(id, ord)) AS o
WHERE places.parent_id = @parent_id::uuid AND places.id = o.id
    AND places.deleted_at IS NULL AND places.position <> o.spot;

-- name: RoomOfPlace :one
-- The room a place is in: itself, or the place above it that is directly
-- under Home. No row for Home, and for a place that is deleted or does not
-- exist. Each step up is a lookup of its own (OFFSET 0 keeps it one): joined,
-- PostgreSQL may read all the places per level.
WITH RECURSIVE above AS (
    SELECT p.id, p.parent_id FROM places p
    WHERE p.id = @id AND p.deleted_at IS NULL
    UNION
    SELECT p.id, p.parent_id FROM above a CROSS JOIN LATERAL (
        SELECT q.id, q.parent_id FROM places q
        WHERE q.id = a.parent_id AND q.deleted_at IS NULL
        OFFSET 0
    ) p
)
SELECT a.id FROM above a JOIN places h ON h.id = a.parent_id
WHERE h.parent_id IS NULL AND h.deleted_at IS NULL;
