-- Rooms (00004_rooms.sql). These run only inside the transactor's household
-- transaction. Each one names the household itself (the repository passes
-- the transaction's household, never a value from a service), and
-- row-level security enforces the same rule a second time.

-- name: LockRooms :exec
-- Serialises the changes to one household's set of rooms (add, remove,
-- reorder) until the transaction ends, so that the limit and the order are
-- read and written without another change in between. A transaction-level
-- advisory lock needs no right on any table. Two households may share a
-- lock by a hash collision, which only makes them wait for each other.
SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.rooms:' || $1::text, 0));

-- name: GetLockTimeout :one
-- The wait the transaction has now (0 is none), to put it back once the
-- household's lock is held.
SELECT current_setting('lock_timeout')::text;

-- name: SetLockTimeout :exec
-- Local to the transaction. Bounds how long it waits for any lock, so that
-- a request queued behind others gives up instead of holding a connection;
-- the repository sets it only around the household's advisory lock.
SELECT set_config('lock_timeout', @wait::text, true);

-- name: ListRooms :many
SELECT id, household_id, name, created_at, updated_at
FROM rooms
WHERE household_id = $1 AND deleted_at IS NULL
ORDER BY position, id;

-- name: CreateRoom :one
-- Placed after every room of the household.
INSERT INTO rooms (id, household_id, name, name_key, position, created_at, updated_at)
SELECT @id::uuid, @household_id::uuid, @name::text, @name_key::text, COALESCE(MAX(position) + 1, 0), @at::timestamptz, @at::timestamptz
FROM rooms
WHERE household_id = @household_id::uuid AND deleted_at IS NULL
RETURNING id, household_id, name, created_at, updated_at;

-- name: RenameRoom :one
UPDATE rooms SET name = $3, name_key = $4, updated_at = $5
WHERE household_id = $1 AND id = $2 AND deleted_at IS NULL
RETURNING id, household_id, name, created_at, updated_at;

-- name: DeleteRoom :one
SELECT public.remove_room(@household_id::uuid, @id::uuid, @actor::uuid, @at::timestamptz)::boolean AS removed;

-- name: ReorderRooms :exec
-- Gives each listed room its place in the list (from 0); a room that is
-- already there is left alone. The unique place of a room is checked when
-- the transaction ends.
UPDATE rooms SET position = o.place, updated_at = @at::timestamptz
FROM (SELECT u.id, (u.ord - 1)::int AS place FROM unnest(@ids::uuid[]) WITH ORDINALITY AS u(id, ord)) AS o
WHERE rooms.household_id = @household_id::uuid AND rooms.id = o.id AND rooms.deleted_at IS NULL AND rooms.position <> o.place;
