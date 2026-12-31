-- Members. A removed member is kept, marked and emptied: every query here
-- leaves them out.

-- name: LockMembers :exec
-- Serialises additions to the household so its headcount and choice of
-- colour are consistent with concurrent invites and joins.
SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.members', 0));

-- name: CreateMember :exec
INSERT INTO members (id, name, colour, language, owner, created_at, updated_at)
VALUES ($1, $2, $3, $4, $5, $6, $6);

-- name: GetMember :one
SELECT id, name, colour, language, owner, created_at, updated_at, time_format, version
FROM members
WHERE id = $1 AND deleted_at IS NULL;

-- name: GetMemberWithHousehold :one
-- The member and the household, in one statement: one snapshot, so that the
-- member's version (which goes up when either changes) names exactly what is
-- read here.
SELECT m.id, m.name, m.colour, m.language, m.owner, m.created_at, m.updated_at, m.time_format, m.version,
    h.time_zone, h.created_at AS household_created_at
FROM members AS m CROSS JOIN household AS h
WHERE m.id = $1 AND m.deleted_at IS NULL;

-- name: UpdateMemberPreferences :one
-- The member's own settings: each one given (not NULL) is written, the
-- others keep their value. A time format, once chosen, is never set back to
-- none here.
UPDATE members SET language = coalesce(sqlc.narg(language), language),
    time_format = coalesce(sqlc.narg(time_format), time_format), updated_at = @updated_at
WHERE id = @id AND deleted_at IS NULL
RETURNING id, name, colour, language, owner, created_at, updated_at, time_format, version;

-- name: UpdateMemberProfile :execrows
-- The member's own name and colour: each one given (not NULL) is written.
UPDATE members SET name = coalesce(sqlc.narg(name), name), colour = coalesce(sqlc.narg(colour), colour), updated_at = @updated_at
WHERE id = @id AND deleted_at IS NULL;

-- name: AdvanceMember :execrows
-- The member's version goes up (the trigger adds one): something Me shows of
-- them changed in another table.
UPDATE members SET updated_at = @updated_at WHERE id = @id AND deleted_at IS NULL;

-- name: ListMembers :many
-- The oldest first.
SELECT id, name, colour, language, owner, created_at, updated_at, time_format, version
FROM members
WHERE deleted_at IS NULL
ORDER BY created_at, id;

-- name: HoldMember :one
-- The row lock conflicts with removal. Once a waiting writer acquires it,
-- the live predicate is checked again against the latest row.
SELECT id FROM members WHERE id = $1 AND deleted_at IS NULL FOR KEY SHARE;

-- name: HoldMemberExclusive :one
-- Like HoldMember, but taking turns with the member's other writers that need
-- a count to be exact: a sign-in that makes or renews a device, the creation
-- of an access token (FOR NO KEY UPDATE: a removal, which takes FOR UPDATE,
-- still waits for it, and the foreign-key checks of other writes do not).
SELECT id FROM members WHERE id = $1 AND deleted_at IS NULL FOR NO KEY UPDATE;

-- name: HoldOwner :one
-- HoldMember, for an act of the owner.
SELECT id FROM members WHERE id = $1 AND owner AND deleted_at IS NULL FOR KEY SHARE;

-- name: LockMemberToRemove :one
SELECT id FROM members WHERE id = $1 AND NOT owner AND deleted_at IS NULL FOR UPDATE;

-- name: LockOwnerToChange :one
-- FOR UPDATE, like a removal: an act of the owner holds the row FOR KEY SHARE
-- (HoldOwner), and a handover waits for it.
SELECT id FROM members WHERE id = $1 AND owner AND deleted_at IS NULL FOR UPDATE;

-- name: SetMemberOwner :execrows
UPDATE members SET owner = @owner, updated_at = @updated_at WHERE id = @id AND deleted_at IS NULL;

-- name: MarkMemberRemoved :exec
-- The row stays for what refers to it, with nothing that says who it was. The
-- colour and the language are not theirs: a row has to have one.
UPDATE members SET deleted_at = @at::timestamptz, deleted_by = @actor::uuid,
    name = '', colour = 'magenta', language = 'en', time_format = NULL, updated_at = @at::timestamptz
WHERE id = @id AND deleted_at IS NULL;
