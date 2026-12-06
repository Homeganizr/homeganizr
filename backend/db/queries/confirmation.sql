-- name: CreatePendingConfirmation :exec
INSERT INTO pending_household_confirmations (token_hash, email, name, password_hash, language, time_zone)
VALUES ($1, $2, $3, $4, $5, $6);

-- name: GetPendingConfirmation :one
-- Read without a row lock so the password check can run outside a transaction.
SELECT email, name, password_hash, language, time_zone, created_at, expires_at
FROM pending_household_confirmations
WHERE token_hash = $1 AND expires_at > statement_timestamp();

-- name: ClaimPendingConfirmation :one
-- Check the clock again after acquiring the row lock, in case another
-- transaction held it until expiry. The caller rolls back on a false result.
DELETE FROM pending_household_confirmations
WHERE token_hash = $1 AND expires_at > statement_timestamp()
RETURNING (expires_at > clock_timestamp())::boolean AS unexpired;

-- name: DeleteExpiredPendingConfirmations :one
SELECT public.sweep_expired_household_confirmations()::bigint AS swept;
