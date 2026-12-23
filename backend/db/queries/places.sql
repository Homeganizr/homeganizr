-- Places (00004_rooms.sql, 00027_places.sql). These run only inside the
-- transactor's household transaction. Each one names the household itself
-- (the repository passes the transaction's household, never a value from a
-- service), and row-level security enforces the same rule a second time.

-- name: LockPlaces :exec
-- Serialises the changes to one household's tree of places until the
-- transaction ends, so that its shape, its names, its size and its order are
-- read and written without another change in between. The database's own
-- checks take the same lock (places_hold_the_tree, remove_place). A
-- transaction-level advisory lock needs no right on any table. Two
-- households may share a lock by a hash collision, which only makes them
-- wait for each other.
SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.places:' || $1::text, 0));

-- name: GetLockTimeout :one
-- The wait the transaction has now (0 is none), to put it back once the
-- household's lock is held.
SELECT current_setting('lock_timeout')::text;

-- name: SetLockTimeout :exec
-- Local to the transaction. Bounds how long it waits for any lock, so that
-- a request queued behind others gives up instead of holding a connection;
-- the repository sets it only around the household's advisory lock.
SELECT set_config('lock_timeout', @wait::text, true);

-- name: ListPlaces :many
-- Every current place, the places of one parent in their order. The service
-- puts the tree together.
SELECT *
FROM places
WHERE household_id = $1 AND deleted_at IS NULL
ORDER BY position, id;

-- name: PlaceTree :many
-- What finds the room of any place: every current place and what holds it.
-- Read whole and walked in Go: PostgreSQL cannot estimate a recursion over
-- all places, and plans the queries it is part of badly.
SELECT id, parent_id, name
FROM places
WHERE household_id = $1 AND deleted_at IS NULL;

-- name: CreateHome :one
INSERT INTO places (id, household_id, name, name_key, position, created_at, updated_at)
VALUES (@id::uuid, @household_id::uuid, @name::text, @name_key::text, 0, @at::timestamptz, @at::timestamptz)
RETURNING *;

-- name: CreatePlace :one
-- Placed after every place of its parent.
INSERT INTO places (id, household_id, parent_id, name, name_key, position, created_at, updated_at)
SELECT @id::uuid, @household_id::uuid, @parent_id::uuid, @name::text, @name_key::text, COALESCE(MAX(position) + 1, 0), @at::timestamptz, @at::timestamptz
FROM places
WHERE household_id = @household_id::uuid AND parent_id = @parent_id::uuid AND deleted_at IS NULL
RETURNING *;

-- name: RenamePlace :one
UPDATE places SET name = $3, name_key = $4, updated_at = $5
WHERE household_id = $1 AND id = $2 AND deleted_at IS NULL
RETURNING *;

-- name: MovePlace :one
-- Placed after every place of its new parent.
UPDATE places SET parent_id = @parent_id::uuid, updated_at = @at::timestamptz,
    position = (SELECT COALESCE(MAX(s.position) + 1, 0) FROM places s
        WHERE s.household_id = @household_id::uuid AND s.parent_id = @parent_id::uuid AND s.deleted_at IS NULL)
WHERE places.household_id = @household_id::uuid AND places.id = @id::uuid AND places.deleted_at IS NULL
RETURNING *;

-- name: DeletePlace :one
SELECT public.remove_place(@household_id::uuid, @id::uuid, @actor::uuid, @at::timestamptz)::boolean AS removed;

-- name: ReorderPlaces :exec
-- Gives each listed place of the parent its position in the list (from 0);
-- one that is already there is left alone. The unique position of a place is
-- checked when the transaction ends.
UPDATE places SET position = o.spot, updated_at = @at::timestamptz
FROM (SELECT u.id, (u.ord - 1)::int AS spot FROM unnest(@ids::uuid[]) WITH ORDINALITY AS u(id, ord)) AS o
WHERE places.household_id = @household_id::uuid AND places.parent_id = @parent_id::uuid AND places.id = o.id
    AND places.deleted_at IS NULL AND places.position <> o.spot;

-- name: RoomOfPlace :one
-- The room a place is in: itself, or the place above it that is directly
-- under Home. No row for Home, and for a place that is not the household's
-- or is deleted. Each step up is a lookup of its own (OFFSET 0 keeps it
-- one): joined, PostgreSQL may read all the household's places per level.
WITH RECURSIVE above AS (
    SELECT p.id, p.parent_id FROM places p
    WHERE p.household_id = @household_id AND p.id = @id AND p.deleted_at IS NULL
    UNION
    SELECT p.id, p.parent_id FROM above a CROSS JOIN LATERAL (
        SELECT q.id, q.parent_id FROM places q
        WHERE q.household_id = @household_id AND q.id = a.parent_id AND q.deleted_at IS NULL
        OFFSET 0
    ) p
)
SELECT a.id FROM above a JOIN places h ON h.household_id = @household_id AND h.id = a.parent_id
WHERE h.parent_id IS NULL;
