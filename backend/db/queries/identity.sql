-- Identity tables (00003_identity.sql): not household data. These run in
-- the identity transaction, or inside a household transaction when a
-- household is created with its first member.

-- name: CreateCredential :exec
INSERT INTO credentials (member_id, household_id, email, password_hash, created_at, updated_at)
VALUES ($1, $2, $3, $4, $5, $5);

-- name: GetCredentialByEmail :one
-- The email is compared as the unique index does, without regard to case.
SELECT member_id, household_id, email, password_hash
FROM credentials
WHERE lower(email) = lower(sqlc.arg(email)::text);

-- name: GetCredentialByMember :one
SELECT member_id, household_id, email, password_hash
FROM credentials
WHERE member_id = $1;

-- name: CreateSession :exec
INSERT INTO sessions (token_hash, member_id, household_id, created_at, last_used_at, expires_at)
VALUES ($1, $2, $3, $4, $4, $5);

-- name: GetSession :one
SELECT token_hash, member_id, household_id, created_at, last_used_at, expires_at
FROM sessions
WHERE token_hash = $1;

-- name: TouchSession :exec
UPDATE sessions SET last_used_at = $2, expires_at = $3
WHERE token_hash = $1;

-- name: DeleteSession :execrows
DELETE FROM sessions WHERE token_hash = $1;

-- name: DeleteExpiredSessions :execrows
DELETE FROM sessions WHERE expires_at <= $1;

-- name: EnsureThrottle :exec
INSERT INTO sign_in_throttles (key) VALUES ($1)
ON CONFLICT (key) DO NOTHING;

-- name: LockThrottle :one
-- Held until the transaction ends, so concurrent tries for one key count
-- one after the other.
SELECT key, failures, level, blocked_until, last_failure_at
FROM sign_in_throttles
WHERE key = $1
FOR UPDATE;

-- name: SaveThrottle :exec
UPDATE sign_in_throttles
SET failures = $2, level = $3, blocked_until = $4, last_failure_at = $5, updated_at = $6
WHERE key = $1;

-- name: DeleteStaleThrottles :execrows
DELETE FROM sign_in_throttles
WHERE updated_at < $1 AND (blocked_until IS NULL OR blocked_until < $1);

-- name: HitRateLimit :one
-- Counts one hit in the key's fixed window, starting a new window when the
-- current one is over, and returns the window and its count.
INSERT INTO rate_limits (key, window_start, hits) VALUES (sqlc.arg(key), sqlc.arg(now), 1)
ON CONFLICT (key) DO UPDATE SET
    window_start = CASE WHEN rate_limits.window_start <= sqlc.arg(window_over) THEN sqlc.arg(now) ELSE rate_limits.window_start END,
    hits = CASE WHEN rate_limits.window_start <= sqlc.arg(window_over) THEN 1 ELSE LEAST(rate_limits.hits, 1000000) + 1 END
RETURNING window_start, hits;

-- name: DeleteStaleRateLimits :execrows
DELETE FROM rate_limits WHERE window_start < $1;
