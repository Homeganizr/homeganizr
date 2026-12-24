-- Agent access: the household's limits and the members' access tokens. A
-- token counts only while its member is not removed.

-- name: GetAgentSettings :one
SELECT agent_access_enabled, agent_disabled_tools, agent_settings_version FROM household;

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
UPDATE household SET
    agent_access_enabled = coalesce(sqlc.narg(enabled)::boolean, agent_access_enabled),
    agent_disabled_tools = ARRAY(
        SELECT DISTINCT t FROM unnest(agent_disabled_tools || @switch_off::text[]) AS t
        WHERE t <> ALL (@switch_on::text[])
        ORDER BY t
    ),
    agent_settings_version = agent_settings_version + 1
WHERE agent_access_enabled IS DISTINCT FROM coalesce(sqlc.narg(enabled)::boolean, agent_access_enabled)
    OR agent_disabled_tools IS DISTINCT FROM ARRAY(
        SELECT DISTINCT t FROM unnest(agent_disabled_tools || @switch_off::text[]) AS t
        WHERE t <> ALL (@switch_on::text[])
        ORDER BY t
    )
RETURNING agent_access_enabled, agent_disabled_tools, agent_settings_version;

-- name: CountActiveAgentTokens :one
-- A member's tokens that work: not revoked and not expired at now.
SELECT count(*) FROM agent_tokens t
JOIN members m ON m.id = t.member_id AND m.deleted_at IS NULL
WHERE t.member_id = @member_id AND t.revoked_at IS NULL AND t.expires_at > @now::timestamptz;

-- name: CountRecentAgentTokens :one
-- The tokens a member created at or after @since, revoked or not.
SELECT count(*) FROM agent_tokens t
JOIN members m ON m.id = t.member_id AND m.deleted_at IS NULL
WHERE t.member_id = @member_id AND t.created_at >= @since::timestamptz;

-- name: CreateAgentToken :exec
INSERT INTO agent_tokens (id, member_id, token_hash, name, access, tools, created_at, expires_at)
VALUES (@id, @member_id, @token_hash, @name, @access, @tools::text[], @created_at, @expires_at);

-- name: ListAgentTokens :many
-- A member's tokens: those that work at @now, the newest first, then those
-- that stopped working (revoked or expired) at or after @listed_since, the
-- most recently ended first; at most @max_rows of them. A token stops
-- working at its revocation if earlier than its expiry, otherwise at its
-- expiry: least(revoked_at, expires_at), as least ignores a NULL. The others
-- stay in the table and are not listed.
SELECT t.id, t.member_id, t.name, t.access, t.tools, t.created_at, t.expires_at, t.last_used_at, t.revoked_at
FROM agent_tokens t
JOIN members m ON m.id = t.member_id AND m.deleted_at IS NULL
WHERE t.member_id = @member_id AND least(t.revoked_at, t.expires_at) >= @listed_since::timestamptz
ORDER BY (t.revoked_at IS NULL AND t.expires_at > @now::timestamptz) DESC,
    CASE WHEN t.revoked_at IS NULL AND t.expires_at > @now::timestamptz THEN t.created_at END DESC,
    least(t.revoked_at, t.expires_at) DESC,
    t.id DESC
LIMIT @max_rows::integer;

-- name: GetAgentTokenForUpdate :one
-- One token of a member, locked until the transaction ends.
SELECT t.id, t.member_id, t.name, t.access, t.tools, t.created_at, t.expires_at, t.last_used_at, t.revoked_at
FROM agent_tokens t
JOIN members m ON m.id = t.member_id AND m.deleted_at IS NULL
WHERE t.member_id = @member_id AND t.id = @id
FOR UPDATE OF t;

-- name: RevokeAgentToken :execrows
-- Those of a removed member are revoked already (RevokeAgentTokensOfMember).
UPDATE agent_tokens SET revoked_at = @at::timestamptz, revoked_by = @member_id::uuid
WHERE member_id = @member_id AND id = @id AND revoked_at IS NULL;

-- name: RevokeAgentTokensOfMember :exec
-- For a member who is removed, by @actor: every token of theirs is revoked,
-- and none names them as the one who revoked it.
UPDATE agent_tokens SET revoked_at = coalesce(revoked_at, @at::timestamptz),
    revoked_by = CASE WHEN revoked_at IS NULL THEN @actor::uuid END
WHERE member_id = @member_id;

-- name: TouchAgentToken :exec
-- Records that the token was used at @at, unless that was recorded less than
-- an hour before (@used_before): a write per use would be a write per call.
UPDATE agent_tokens SET last_used_at = @at::timestamptz
WHERE id = @id AND revoked_at IS NULL
    AND (last_used_at IS NULL OR last_used_at < @used_before::timestamptz);

-- name: GetAgentTokenByHash :one
SELECT t.id, t.member_id, t.access, t.tools, t.expires_at, t.last_used_at, t.revoked_at
FROM agent_tokens t
JOIN members m ON m.id = t.member_id AND m.deleted_at IS NULL
WHERE t.token_hash = $1;
