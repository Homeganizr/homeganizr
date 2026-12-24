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

-- name: HoldCredentialVerifier :one
-- Household transaction: holds the member's live credential until the
-- transaction ends, and says whether its verifier is still the one given.
SELECT public.hold_credential_verifier(@household_id::uuid, @member_id::uuid, @password_hash::text)::boolean AS held;

-- name: CreateSession :exec
-- Household transaction.
INSERT INTO sessions (token_hash, member_id, household_id, device_id, created_at, last_used_at, expires_at)
VALUES ($1, $2, $3, $4, $5, $6, $7);

-- name: GetSession :one
-- Identity transaction presenting the token hash.
SELECT token_hash, member_id, household_id, created_at, last_used_at, expires_at
FROM sessions
WHERE token_hash = $1;

-- name: TouchSession :execrows
-- Identity transaction presenting the token hash. The new end is never past
-- the session's absolute end, max_life_seconds after its start, whatever the
-- caller passes.
UPDATE sessions
SET last_used_at = sqlc.arg(last_used_at)::timestamptz,
    expires_at = LEAST(sqlc.arg(expires_at)::timestamptz, created_at + make_interval(secs => sqlc.arg(max_life_seconds)::double precision))
WHERE token_hash = sqlc.arg(token_hash)::bytea;

-- name: FindSession :one
-- Household transaction: a session of this household, with the device it
-- belongs to (NULL for none).
SELECT token_hash, member_id, household_id, device_id, created_at, last_used_at, expires_at
FROM sessions
WHERE household_id = $1 AND token_hash = $2;

-- name: CheckSessionLive :one
-- Household transaction, the last statement of a request's work: says whether
-- the session the request was identified with is still on at now (not ended
-- by its use, nor by its age: born_after is now less the absolute length,
-- which the caller owns), and whether this transaction has written anything
-- (it then holds an id), which tells the caller whether a plain look is
-- enough or the row must be held until commit.
SELECT EXISTS (
           SELECT 1 FROM sessions
           WHERE household_id = @household_id AND token_hash = @token_hash
             AND expires_at > @now AND created_at > @born_after
       ) AS live,
       (txid_current_if_assigned() IS NOT NULL)::boolean AS wrote;

-- name: HoldSessionLive :one
-- Household transaction, the last statement of a request's work that wrote: the
-- session row, held FOR KEY SHARE until commit, which a deletion of the row
-- conflicts with and the renewal's update does not. No row when it is gone
-- or past either end: the work is then rolled back.
SELECT token_hash FROM sessions
WHERE household_id = @household_id AND token_hash = @token_hash
  AND expires_at > @now AND created_at > @born_after
FOR KEY SHARE;

-- name: DeleteSessionsOfMember :many
-- Household transaction: every session of the member ends, whether it has a
-- device or not, and says which.
DELETE FROM sessions
WHERE household_id = $1 AND member_id = $2
RETURNING token_hash, member_id;

-- name: DeleteSession :execrows
-- Identity transaction presenting the token hash.
DELETE FROM sessions WHERE token_hash = $1;

-- name: EndSession :execrows
-- Household transaction: a device of this household signs out.
DELETE FROM sessions WHERE household_id = $1 AND token_hash = $2;

-- name: DeleteExpiredSessions :one
-- Identity transaction: through the owner's function, which shows no row to
-- the caller and deletes only the sessions that have ended by the
-- database's clock.
SELECT sweep_expired_sessions()::bigint AS swept;
