-- Agent access (00012): the household's limits and the members' access
-- tokens. Every query but GetAgentTokenByHash runs inside the transactor's
-- household transaction and names the household itself; row-level security
-- enforces the same rule a second time.

-- name: GetAgentSettings :one
SELECT agent_access_enabled, agent_disabled_tools FROM households WHERE id = $1;

-- name: UpdateAgentSettings :one
-- Each setting given (not NULL) is written, the other keeps its value.
UPDATE households SET
    agent_access_enabled = coalesce(sqlc.narg(enabled), agent_access_enabled),
    agent_disabled_tools = coalesce(sqlc.narg(disabled_tools)::text[], agent_disabled_tools)
WHERE id = @id
RETURNING agent_access_enabled, agent_disabled_tools;

-- name: LockAgentTokenOwner :one
-- Before a token is created: holds the member's row until the transaction
-- ends, so that two creations for one member count their active tokens one
-- after the other and the cap holds. FOR NO KEY UPDATE waits for another
-- creation and for a removal under way (which then leaves no row), and does
-- not wait for the writes that only hold the row with the lock a foreign key
-- check takes.
SELECT id FROM members WHERE household_id = $1 AND id = $2 FOR NO KEY UPDATE;

-- name: CountActiveAgentTokens :one
-- A member's tokens that work: not revoked and not expired at now.
SELECT count(*) FROM agent_tokens
WHERE household_id = @household_id AND member_id = @member_id
    AND revoked_at IS NULL AND expires_at > @now;

-- name: CreateAgentToken :exec
INSERT INTO agent_tokens (id, household_id, member_id, token_hash, name, access, tools, created_at, expires_at)
VALUES (@id, @household_id, @member_id, @token_hash, @name, @access, @tools::text[], @created_at, @expires_at);

-- name: ListAgentTokens :many
-- A member's tokens, the newest first: those that work, and those that
-- stopped working (revoked or expired) at or after listed_since. The others
-- stay in the table and are not listed.
SELECT id, member_id, name, access, tools, created_at, expires_at, last_used_at, revoked_at
FROM agent_tokens
WHERE household_id = @household_id AND member_id = @member_id
    AND (CASE WHEN revoked_at IS NOT NULL AND revoked_at < expires_at THEN revoked_at ELSE expires_at END) >= @listed_since::timestamptz
ORDER BY created_at DESC, id DESC;

-- name: GetAgentToken :one
-- One token of a member, locked until the transaction ends.
SELECT id, member_id, name, access, tools, created_at, expires_at, last_used_at, revoked_at
FROM agent_tokens
WHERE household_id = @household_id AND member_id = @member_id AND id = @id
FOR UPDATE;

-- name: RevokeAgentToken :execrows
UPDATE agent_tokens SET revoked_at = @at::timestamptz, revoked_by = @member_id::uuid
WHERE household_id = @household_id AND member_id = @member_id AND id = @id AND revoked_at IS NULL;

-- name: TouchAgentToken :exec
-- Records that the token was used at @at, unless that was recorded less than
-- an hour before (@used_before): a write per use would be a write per call.
UPDATE agent_tokens SET last_used_at = @at::timestamptz
WHERE household_id = @household_id AND id = @id
    AND (last_used_at IS NULL OR last_used_at < @used_before::timestamptz);

-- name: GetAgentTokenByHash :one
-- Identity transaction presenting the hash (app.agent_token_hash): the one
-- token it names, whatever its household.
SELECT id, household_id, member_id, access, tools, expires_at, last_used_at, revoked_at
FROM agent_tokens
WHERE token_hash = $1;
