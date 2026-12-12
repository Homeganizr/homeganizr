-- Password reset links (00016_password_resets.sql). Issue, Find and Discard
-- run in an identity transaction presenting the link's hash
-- (app.password_reset_token_hash), and Issue also the email
-- (app.sign_in_email); the policies show that one row and nothing else.
-- Supersede and Redeem run in a household transaction, through the owner's
-- functions, which name the household themselves.

-- name: IssuePasswordReset :one
-- The link of the member whose live credential has the email, if any: no
-- credential, no row. The database's clock sets when it stops working.
INSERT INTO password_resets (token_hash, member_id, household_id, expires_at)
SELECT sqlc.arg(token_hash)::bytea, c.member_id, c.household_id,
       statement_timestamp() + sqlc.arg(lifetime_us)::bigint * interval '1 microsecond'
FROM credentials c
WHERE c.email = sqlc.arg(email)
RETURNING member_id, household_id, expires_at;

-- name: FindPasswordReset :one
-- A link that has not run out by the database's clock.
SELECT member_id, household_id, expires_at
FROM password_resets
WHERE token_hash = $1 AND expires_at > statement_timestamp();

-- name: DiscardPasswordReset :execrows
DELETE FROM password_resets WHERE token_hash = $1;

-- name: SupersedePasswordResets :one
SELECT public.supersede_password_resets(@household_id::uuid, @token_hash::bytea)::bigint AS retired;

-- name: ResetMemberPassword :one
-- The database checks expiry with its own clock after holding the member's
-- row and deleting the link. The caller rolls back on a false result.
SELECT public.reset_member_password(@household_id::uuid, @member_id::uuid, @token_hash::bytea, @password_hash::text)::boolean AS reset;

-- name: DeleteExpiredPasswordResets :one
SELECT public.sweep_expired_password_resets()::bigint AS swept;
