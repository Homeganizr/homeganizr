-- How members sign in, and their sessions. A removed member's credential is
-- kept, retired: every query here leaves it out. Sessions are deleted when
-- they end.

-- name: CreateCredential :exec
INSERT INTO credentials (member_id, email, password_hash, created_at, updated_at)
VALUES ($1, $2, $3, $4, $4);

-- name: GetCredentialByEmail :one
-- The email is the stored form, compared as it is.
SELECT member_id, email, password_hash::text AS password_hash
FROM credentials
WHERE email = $1 AND retired_at IS NULL;

-- name: GetCredentialByMember :one
SELECT member_id, email, password_hash::text AS password_hash
FROM credentials
WHERE member_id = $1 AND retired_at IS NULL;

-- name: HoldCredentialVerifier :one
-- Holds the member's credential until the transaction ends, if its verifier
-- is still the one given.
SELECT member_id FROM credentials
WHERE member_id = @member_id AND retired_at IS NULL AND password_hash = @password_hash::text
FOR SHARE;

-- name: SetPassword :execrows
UPDATE credentials SET password_hash = @password_hash::text, updated_at = @at
WHERE member_id = @member_id AND retired_at IS NULL;

-- name: SetEmail :execrows
UPDATE credentials SET email = @email, updated_at = @at
WHERE member_id = @member_id AND retired_at IS NULL;

-- name: RetireCredential :exec
UPDATE credentials SET retired_at = @at::timestamptz, password_hash = NULL
WHERE member_id = @member_id AND retired_at IS NULL;

-- name: CreateSession :exec
INSERT INTO sessions (token_hash, member_id, device_id, created_at, last_used_at, expires_at)
VALUES ($1, $2, $3, $4, $5, $6);

-- name: GetSession :one
SELECT token_hash, member_id, device_id, created_at, last_used_at, expires_at
FROM sessions
WHERE token_hash = $1;

-- name: GetSessionWithMember :one
-- What identifying a request reads, in one statement. The join keeps the
-- session of a removed member, with no member: the caller still ends one that
-- is over, and refuses the rest. The member is filtered as by GetMember.
SELECT s.token_hash, s.member_id, s.device_id, s.created_at, s.last_used_at, s.expires_at,
    m.language, m.time_format
FROM sessions AS s
LEFT JOIN members AS m ON m.id = s.member_id AND m.deleted_at IS NULL
WHERE s.token_hash = $1;

-- name: TouchSession :execrows
-- The new end is never past the session's absolute end, max_life_seconds
-- after its start, whatever the caller passes.
UPDATE sessions
SET last_used_at = sqlc.arg(last_used_at)::timestamptz,
    expires_at = LEAST(sqlc.arg(expires_at)::timestamptz, created_at + make_interval(secs => sqlc.arg(max_life_seconds)::double precision))
WHERE token_hash = sqlc.arg(token_hash)::bytea;

-- name: CheckSessionLive :one
-- The last statement of a request's work: says whether the session the
-- request was identified with is still on at now (not ended by its use, nor
-- by its age: born_after is now less the absolute length, which the caller
-- owns), and whether this transaction has written anything (it then holds an
-- id), which tells the caller whether a plain look is enough or the row must
-- be held until commit.
SELECT EXISTS (
           SELECT 1 FROM sessions
           WHERE token_hash = @token_hash AND expires_at > @now AND created_at > @born_after
       ) AS live,
       (txid_current_if_assigned() IS NOT NULL)::boolean AS wrote;

-- name: HoldSessionLive :one
-- The last statement of a request's work that wrote: the session row, held
-- FOR KEY SHARE until commit, which a deletion of the row conflicts with and
-- the renewal's update does not. No row when it is gone or past either end:
-- the work is then rolled back.
SELECT token_hash FROM sessions
WHERE token_hash = @token_hash AND expires_at > @now AND created_at > @born_after
FOR KEY SHARE;

-- name: DeleteSession :execrows
DELETE FROM sessions WHERE token_hash = $1;

-- name: DeleteSessionsOfMember :many
-- Every session of the member ends, and says which. They are taken in the
-- order of their hashes.
WITH held AS (
    SELECT s.token_hash FROM sessions s WHERE s.member_id = $1 ORDER BY s.token_hash FOR UPDATE
)
DELETE FROM sessions USING held WHERE sessions.token_hash = held.token_hash
RETURNING sessions.token_hash, sessions.member_id;

-- name: DeleteSessionsOfDevices :many
-- The sessions of these devices end, and say which.
DELETE FROM sessions
WHERE device_id = ANY(sqlc.arg(ids)::uuid[])
RETURNING token_hash, member_id;

-- name: DeleteExpiredSessions :execrows
-- At most @most sessions that are over. It passes over those another
-- transaction holds, so it never waits.
WITH due AS (
    SELECT s.token_hash FROM sessions s
    WHERE s.expires_at <= @now
    ORDER BY s.expires_at
    LIMIT @most::integer
    FOR UPDATE SKIP LOCKED
)
DELETE FROM sessions USING due WHERE sessions.token_hash = due.token_hash;
