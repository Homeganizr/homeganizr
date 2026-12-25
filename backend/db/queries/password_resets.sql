-- Password reset links. They are deleted when used, replaced or run out, and
-- with the member they belong to.

-- name: CreatePasswordReset :exec
INSERT INTO password_resets (token_hash, member_id, created_at, expires_at) VALUES ($1, $2, $3, $4);

-- name: GetPasswordReset :one
SELECT member_id, expires_at FROM password_resets WHERE token_hash = $1;

-- name: UsePasswordReset :one
-- Deletes the member's link and gives its end. Of two uses of one link, the
-- second waits for the first and then finds nothing.
DELETE FROM password_resets WHERE member_id = @member_id AND token_hash = @token_hash
RETURNING expires_at;

-- name: DeletePasswordReset :exec
DELETE FROM password_resets WHERE token_hash = $1;

-- name: DeletePasswordResetsOfMember :exec
DELETE FROM password_resets WHERE member_id = $1;

-- name: DeleteEarlierPasswordResets :exec
-- The links of the same member that are older than the one with this hash.
-- None when that one is gone.
DELETE FROM password_resets AS r USING password_resets AS k
WHERE k.token_hash = $1 AND r.member_id = k.member_id
    AND (r.created_at, r.token_hash) < (k.created_at, k.token_hash);

-- name: DeleteExpiredPasswordResets :execrows
-- At most @most links that have run out. It passes over those another
-- transaction holds, so it never waits.
WITH due AS (
    SELECT p.token_hash FROM password_resets p
    WHERE p.expires_at <= @now
    ORDER BY p.expires_at
    LIMIT @most::integer
    FOR UPDATE SKIP LOCKED
)
DELETE FROM password_resets USING due WHERE password_resets.token_hash = due.token_hash;
