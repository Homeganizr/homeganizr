-- Identity tables (00003_identity.sql). credentials and sessions have forced
-- row-level security: a query below sees a row only when the transaction is
-- scoped to its household (household transaction) or presents its email or
-- token hash (identity transaction). Each query also names what it is
-- after; the policies check it again.

-- name: CreateCredential :exec
-- Household transaction.
INSERT INTO credentials (member_id, household_id, email, password_hash, created_at, updated_at)
VALUES ($1, $2, $3, $4, $5, $5);

-- name: GetCredentialByEmail :one
-- Identity transaction presenting the email. The email is the normalised
-- form, compared as stored.
SELECT member_id, household_id, email, password_hash
FROM credentials
WHERE email = $1;

-- name: GetCredentialByMember :one
-- Household transaction.
SELECT member_id, household_id, email, password_hash
FROM credentials
WHERE household_id = $1 AND member_id = $2;

-- name: CreateSession :exec
-- Household transaction.
INSERT INTO sessions (token_hash, member_id, household_id, created_at, last_used_at, expires_at)
VALUES ($1, $2, $3, $4, $4, $5);

-- name: GetSession :one
-- Identity transaction presenting the token hash.
SELECT token_hash, member_id, household_id, last_used_at, expires_at
FROM sessions
WHERE token_hash = $1;

-- name: TouchSession :execrows
-- Identity transaction presenting the token hash.
UPDATE sessions SET last_used_at = $2, expires_at = $3
WHERE token_hash = $1;

-- name: DeleteSession :execrows
-- Identity transaction presenting the token hash.
DELETE FROM sessions WHERE token_hash = $1;

-- name: EndSession :execrows
-- Household transaction: a device of this household signs out.
DELETE FROM sessions WHERE household_id = $1 AND token_hash = $2;

-- name: DeleteExpiredSessions :one
-- Identity transaction: through the owner's function, which sees no row to
-- the caller.
SELECT sweep_expired_sessions(sqlc.arg(cutoff)::timestamptz)::bigint AS swept;

-- name: FindThrottle :one
-- Held until the transaction ends, so concurrent tries for one key count
-- one after the other.
SELECT key, failures, level, blocked_until, last_failure_at, counting_since
FROM sign_in_throttles
WHERE key = $1
FOR UPDATE;

-- name: CreateThrottle :one
-- For a key FindThrottle did not find: creates its row, or, if a try running
-- alongside created it first, takes that row and its lock (the no-op update
-- locks it). Either way the row is locked until the transaction ends.
INSERT INTO sign_in_throttles (key) VALUES ($1)
ON CONFLICT (key) DO UPDATE SET failures = sign_in_throttles.failures
RETURNING key, failures, level, blocked_until, last_failure_at, counting_since;

-- name: SaveThrottle :exec
UPDATE sign_in_throttles
SET failures = $2, level = $3, blocked_until = $4, last_failure_at = $5, counting_since = $6, updated_at = $7
WHERE key = $1;

-- name: DeleteStaleThrottles :execrows
-- A throttle untouched since before and not paused at now counts nothing any
-- more: the next wrong try would start from zero anyway.
DELETE FROM sign_in_throttles
WHERE updated_at < sqlc.arg(before) AND (blocked_until IS NULL OR blocked_until <= sqlc.arg(now));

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
