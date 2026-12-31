-- Two-step sign-in: the secret a member shares with their authenticator app,
-- their recovery codes, and the sign-ins that wait for a code. Every write
-- holds the member's row first.

-- name: PutTwoStepSetup :execrows
-- Takes the place of an earlier set-up. It never touches one that is on.
INSERT INTO two_step (member_id, secret, created_at, expires_at) VALUES (@member_id, @secret, @created_at, @expires_at::timestamptz)
ON CONFLICT (member_id) DO UPDATE
SET secret = excluded.secret, created_at = excluded.created_at, expires_at = excluded.expires_at, last_step = 0
WHERE two_step.confirmed_at IS NULL;

-- name: GetTwoStep :one
SELECT member_id, secret, expires_at, confirmed_at, last_step, wrong_codes, codes_wait_until FROM two_step WHERE member_id = $1;

-- name: ConfirmTwoStep :execrows
UPDATE two_step SET confirmed_at = @at::timestamptz, expires_at = NULL, last_step = @step
WHERE member_id = @member_id AND confirmed_at IS NULL;

-- name: UseTwoStepCode :execrows
-- A code of a step that is not after the last one accepted changes nothing. One
-- that is taken starts the count of wrong codes again.
UPDATE two_step SET last_step = @step, wrong_codes = 0, codes_wait_until = NULL
WHERE member_id = @member_id AND confirmed_at IS NOT NULL AND last_step < @step;

-- name: SaveWrongCodes :execrows
UPDATE two_step SET wrong_codes = @wrong_codes, codes_wait_until = sqlc.narg(codes_wait_until)
WHERE member_id = @member_id AND confirmed_at IS NOT NULL;

-- name: DeleteTwoStep :execrows
-- With the recovery codes and the sign-ins that wait. Counts one that was on.
DELETE FROM two_step WHERE member_id = $1 AND confirmed_at IS NOT NULL;

-- name: DeleteTwoStepSetup :exec
DELETE FROM two_step WHERE member_id = $1 AND confirmed_at IS NULL;

-- name: ListTwoStepMembers :many
-- Who has it on.
SELECT member_id FROM two_step WHERE confirmed_at IS NOT NULL;

-- name: DeleteExpiredTwoStepSetups :execrows
WITH due AS (
    SELECT t.member_id FROM two_step t
    WHERE t.expires_at <= @now
    ORDER BY t.expires_at
    LIMIT @most::integer
    FOR UPDATE SKIP LOCKED
)
DELETE FROM two_step USING due WHERE two_step.member_id = due.member_id;

-- name: DeleteRecoveryCodes :exec
DELETE FROM recovery_codes WHERE member_id = $1;

-- name: AddRecoveryCodes :exec
INSERT INTO recovery_codes (member_id, code_hash)
SELECT @member_id::uuid, unnest(sqlc.arg(code_hashes)::bytea[]);

-- name: UseRecoveryCode :execrows
DELETE FROM recovery_codes WHERE member_id = @member_id AND code_hash = @code_hash;

-- name: CountRecoveryCodes :one
SELECT count(*) FROM recovery_codes WHERE member_id = $1;

-- name: CreateSecondStep :exec
INSERT INTO second_steps (proof_hash, cookie_hash, member_id, device_id, created_at, expires_at)
VALUES (@proof_hash, @cookie_hash, @member_id, sqlc.narg(device_id), @created_at, @expires_at);

-- name: GetSecondStep :one
-- Both values have to be those of one sign-in: the one of the request, and the
-- one of the browser's cookie.
SELECT member_id, device_id, failures, expires_at FROM second_steps WHERE proof_hash = @proof_hash AND cookie_hash = @cookie_hash;

-- name: FailSecondStep :one
UPDATE second_steps SET failures = failures + 1 WHERE proof_hash = $1 RETURNING failures;

-- name: DeleteSecondStep :execrows
DELETE FROM second_steps WHERE proof_hash = $1;

-- name: DeleteSecondStepsOfMember :exec
DELETE FROM second_steps WHERE member_id = $1;

-- name: DeleteExpiredSecondStepsOfMember :exec
DELETE FROM second_steps WHERE member_id = @member_id AND expires_at <= @now;

-- name: DeleteExpiredSecondSteps :execrows
WITH due AS (
    SELECT s.proof_hash FROM second_steps s
    WHERE s.expires_at <= @now
    ORDER BY s.expires_at
    LIMIT @most::integer
    FOR UPDATE SKIP LOCKED
)
DELETE FROM second_steps USING due WHERE second_steps.proof_hash = due.proof_hash;
