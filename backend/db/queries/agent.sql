-- Agent access (00012): the household's limits and the members' access
-- tokens. Every query but GetAgentTokenByHash runs inside the transactor's
-- household transaction and names the household itself; row-level security
-- enforces the same rule a second time.

-- name: GetAgentSettings :one
SELECT agent_access_enabled, agent_disabled_tools, agent_settings_version FROM households WHERE id = $1;

-- name: UpdateAgentSettings :one
-- Applies a change to the limits in one statement, against the row as it is
-- when the statement writes: enabled is written when given (not NULL), the
-- tools in switch_off are added to the switched-off list and those in
-- switch_on taken out; every other tool keeps its state. Two changes at the
-- same moment are applied one after the other, the second against the
-- first's result (PostgreSQL evaluates the SET and WHERE again on the newest
-- row), so neither undoes the other. The list is kept sorted and without
-- repeats. The version grows only when something changes: no row comes back
-- when the change would leave everything as it is.
UPDATE households SET
    agent_access_enabled = coalesce(sqlc.narg(enabled)::boolean, agent_access_enabled),
    agent_disabled_tools = ARRAY(
        SELECT DISTINCT t FROM unnest(agent_disabled_tools || @switch_off::text[]) AS t
        WHERE t <> ALL (@switch_on::text[])
        ORDER BY t
    ),
    agent_settings_version = agent_settings_version + 1
WHERE id = @id
    AND (agent_access_enabled IS DISTINCT FROM coalesce(sqlc.narg(enabled)::boolean, agent_access_enabled)
        OR agent_disabled_tools IS DISTINCT FROM ARRAY(
            SELECT DISTINCT t FROM unnest(agent_disabled_tools || @switch_off::text[]) AS t
            WHERE t <> ALL (@switch_on::text[])
            ORDER BY t
        ))
RETURNING agent_access_enabled, agent_disabled_tools, agent_settings_version;

-- name: LockAgentTokenOwner :one
-- Before a token is created: holds the member's row until the transaction
-- ends, so that two creations for one member count their active tokens one
-- after the other and the cap holds. FOR NO KEY UPDATE waits for another
-- creation and for a removal under way (which then leaves no row), and does
-- not wait for the writes that only hold the row with the lock a foreign key
-- check takes.
SELECT id FROM members WHERE household_id = $1 AND id = $2 AND deleted_at IS NULL FOR NO KEY UPDATE;

-- name: CountActiveAgentTokens :one
-- A member's tokens that work: not revoked and not expired at now.
SELECT count(*) FROM agent_tokens
WHERE household_id = @household_id AND member_id = @member_id
    AND least(revoked_at, expires_at) > @now::timestamptz
    AND revoked_at IS NULL;

-- name: CountRecentAgentTokens :one
-- The tokens a member created at or after @since, revoked or not.
SELECT count(*) FROM agent_tokens
WHERE household_id = @household_id AND member_id = @member_id
    AND created_at >= @since::timestamptz;

-- name: CreateAgentToken :exec
INSERT INTO agent_tokens (id, household_id, member_id, token_hash, name, access, tools, created_at, expires_at)
VALUES (@id, @household_id, @member_id, @token_hash, @name, @access, @tools::text[], @created_at, @expires_at);

-- name: ListAgentTokens :many
-- A member's tokens: those that work at @now, the newest first, then those
-- that stopped working (revoked or expired) at or after @listed_since, the
-- most recently ended first; at most @max_rows of them. A token stops
-- working at its revocation if earlier than its expiry, otherwise at its
-- expiry: least(revoked_at, expires_at), as least ignores a NULL. The others
-- stay in the table and are not listed.
SELECT id, member_id, name, access, tools, created_at, expires_at, last_used_at, revoked_at
FROM agent_tokens
WHERE household_id = @household_id AND member_id = @member_id
    AND least(revoked_at, expires_at) >= @listed_since::timestamptz
ORDER BY (revoked_at IS NULL AND expires_at > @now::timestamptz) DESC,
    CASE WHEN revoked_at IS NULL AND expires_at > @now::timestamptz THEN created_at END DESC,
    least(revoked_at, expires_at) DESC,
    id DESC
LIMIT @max_rows::integer;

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
