-- Remembered devices. A removed device is kept, marked, as long as its member:
-- every query here leaves it out, but the one that erases a removed member's.
--
-- Lock order of whatever ends devices or sessions: the member's row, then
-- their devices by id, then their sessions.

-- name: FindDeviceForSignIn :one
-- The device among those presented that belongs to the member with this email,
-- locked until the transaction ends so that tries at its password are counted
-- one after the other. The join on the email is what makes a marker of
-- another member, or of an email with no account, find nothing.
SELECT d.id, d.member_id, d.marker_hash, d.browser, d.system, d.last_used_at,
       d.failures, d.level, d.blocked_until, d.last_failure_at, d.counting_since
FROM devices d
JOIN credentials c ON c.member_id = d.member_id
WHERE c.email = @email AND d.marker_hash = ANY(sqlc.arg(marker_hashes)::bytea[])
    AND d.removed_at IS NULL AND d.last_used_at > @after
ORDER BY d.last_used_at DESC, d.id
LIMIT 1
FOR UPDATE OF d;

-- name: GetDeviceForUpdate :one
-- A device of the member, locked until the transaction ends, so that tries at
-- the member's password from it are counted one after the other.
SELECT id, member_id, marker_hash, browser, system, last_used_at,
       failures, level, blocked_until, last_failure_at, counting_since
FROM devices
WHERE member_id = @member_id AND id = @id AND removed_at IS NULL
FOR UPDATE;

-- name: GetDevice :one
SELECT id, member_id, marker_hash, browser, system, last_used_at,
       failures, level, blocked_until, last_failure_at, counting_since
FROM devices
WHERE id = $1 AND removed_at IS NULL;

-- name: SaveDeviceTries :execrows
UPDATE devices
SET failures = @failures, level = @level, blocked_until = @blocked_until, last_failure_at = @last_failure_at, counting_since = @counting_since
WHERE id = @id AND removed_at IS NULL;

-- name: CreateDevice :exec
INSERT INTO devices (id, member_id, marker_hash, browser, system, created_at, last_used_at)
VALUES ($1, $2, $3, $4, $5, $6, $6);

-- name: RotateDevice :execrows
-- A new marker for the device, the label as of now and the time. The count of
-- wrong tries (and its pause) is cleared only when clear_tries says so, which
-- a sign-in does after the right password; a replacement of the session that
-- asked for no password keeps it as it is.
UPDATE devices
SET marker_hash = @marker_hash, browser = @browser, system = @system, last_used_at = @last_used_at,
    failures = CASE WHEN @clear_tries::boolean THEN 0 ELSE failures END,
    level = CASE WHEN @clear_tries::boolean THEN 0 ELSE level END,
    blocked_until = CASE WHEN @clear_tries::boolean THEN NULL ELSE blocked_until END,
    last_failure_at = CASE WHEN @clear_tries::boolean THEN NULL ELSE last_failure_at END,
    counting_since = CASE WHEN @clear_tries::boolean THEN NULL ELSE counting_since END
WHERE id = @id AND removed_at IS NULL;

-- name: ListCurrentDevices :many
-- The member's devices that count, the one used longest ago first.
SELECT id, last_used_at
FROM devices
WHERE member_id = $1 AND removed_at IS NULL AND last_used_at > $2
ORDER BY last_used_at, id;

-- name: LockDevices :many
SELECT id FROM devices
WHERE id = ANY(sqlc.arg(ids)::uuid[]) AND removed_at IS NULL
ORDER BY id
FOR UPDATE;

-- name: LiveMarkerHashes :many
-- Of these marker hashes, the ones that belong to a current device.
SELECT marker_hash FROM devices
WHERE marker_hash = ANY(sqlc.arg(hashes)::bytea[]) AND removed_at IS NULL AND last_used_at > @after;

-- name: DeleteDevices :exec
DELETE FROM devices WHERE id = ANY(sqlc.arg(ids)::uuid[]) AND removed_at IS NULL;

-- name: ListMemberDevices :many
-- The member's devices that are remembered, with whether each has a session
-- that is still on.
SELECT d.id, d.browser, d.system, d.last_used_at,
       EXISTS (SELECT 1 FROM sessions s WHERE s.device_id = d.id AND s.expires_at > @now AND s.created_at > @born_after) AS signed_in
FROM devices d
WHERE d.member_id = @member_id AND d.removed_at IS NULL AND d.last_used_at > @after
ORDER BY d.last_used_at DESC, d.id;

-- name: RemoveDevice :execrows
-- The member removes one of their devices: the row stays, marked, and what
-- made it remembered is erased.
UPDATE devices SET removed_at = @at::timestamptz, removed_by = @member_id::uuid, marker_hash = NULL
WHERE member_id = @member_id::uuid AND id = @id AND removed_at IS NULL AND last_used_at > @after;

-- name: RemoveDevicesOfMember :exec
-- Every device of the member, but the one to keep if there is one, is
-- removed by @actor. All are taken in id order first, the kept one too.
WITH held AS MATERIALIZED (
    SELECT h.id FROM devices h
    WHERE h.member_id = @member_id AND h.removed_at IS NULL
    ORDER BY h.id
    FOR UPDATE
)
UPDATE devices AS d SET removed_at = @at::timestamptz, removed_by = @actor::uuid, marker_hash = NULL
FROM held
WHERE d.id = held.id AND d.id IS DISTINCT FROM sqlc.narg(keep)::uuid;

-- name: DeleteDevicesOfMember :exec
-- For a member who is removed: every device of theirs, those they removed
-- before too, with the sessions and the sign-ins that wait on them. They are
-- taken in id order.
WITH held AS MATERIALIZED (
    SELECT h.id FROM devices h
    WHERE h.member_id = $1
    ORDER BY h.id
    FOR UPDATE
)
DELETE FROM devices USING held WHERE devices.id = held.id;

-- name: TouchDevice :exec
UPDATE devices SET last_used_at = $2 WHERE id = $1 AND removed_at IS NULL;

-- name: DeleteStaleDevices :execrows
-- At most @most devices last used at or before @unused_since, with their
-- sessions. It passes over those another transaction holds, so it never
-- waits.
WITH due AS (
    SELECT s.id FROM devices s
    WHERE s.removed_at IS NULL AND s.last_used_at <= @unused_since
    ORDER BY s.last_used_at
    LIMIT @most::integer
    FOR UPDATE SKIP LOCKED
)
DELETE FROM devices USING due WHERE devices.id = due.id;
