-- Assistants connected with OAuth: what waits for a member's approval, and the
-- connections. A connection counts only while its member is not removed.

-- name: CreateOAuthApproval :exec
INSERT INTO oauth_approvals (proof_hash, cookie_hash, member_id, client_id, return_to, state, code_challenge, asked, created_at, expires_at)
VALUES (@proof_hash, @cookie_hash, @member_id, @client_id, @return_to, @state, @code_challenge, @asked, @created_at, @expires_at);

-- name: GetOAuthApproval :one
-- Both values have to be those of one approval: the one of the page, and the
-- one of the browser's cookie.
SELECT proof_hash, member_id, client_id, client_name, client_site, return_to, state, code_challenge, asked, expires_at,
    access, code_expires_at, connection_id
FROM oauth_approvals WHERE proof_hash = @proof_hash AND cookie_hash = @cookie_hash;

-- name: NameOAuthApproval :execrows
UPDATE oauth_approvals SET client_name = @client_name::text, client_site = sqlc.narg(client_site)
WHERE proof_hash = @proof_hash AND code_hash IS NULL;

-- name: ApproveOAuthApproval :execrows
-- A member who presses twice gets a second code in place of the first, as long
-- as neither was exchanged.
UPDATE oauth_approvals SET access = @access::text, code_hash = @code_hash::bytea, code_expires_at = @code_expires_at::timestamptz
WHERE proof_hash = @proof_hash AND connection_id IS NULL AND client_name IS NOT NULL;

-- name: DeleteOAuthApproval :execrows
DELETE FROM oauth_approvals WHERE proof_hash = $1 AND connection_id IS NULL;

-- name: GetOAuthApprovalByCode :one
SELECT proof_hash, member_id, client_id, client_name, client_site, return_to, state, code_challenge, asked, expires_at,
    access, code_expires_at, connection_id
FROM oauth_approvals WHERE code_hash = @code_hash::bytea;

-- name: UseOAuthCode :execrows
-- Of two requests with one code, a single one finds it unused.
UPDATE oauth_approvals SET connection_id = @connection_id::uuid
WHERE code_hash = @code_hash::bytea AND connection_id IS NULL;

-- name: DeleteOAuthApprovalsOfMember :exec
DELETE FROM oauth_approvals WHERE member_id = $1;

-- name: DropWaitingOAuthApprovals :exec
-- An approval whose code was exchanged stays until it runs out: the code, if it
-- comes back, still ends the connection.
DELETE FROM oauth_approvals WHERE member_id = $1 AND connection_id IS NULL;

-- name: DeleteExpiredOAuthApprovals :execrows
WITH due AS (
    SELECT a.proof_hash FROM oauth_approvals a
    WHERE a.expires_at <= @now
    ORDER BY a.expires_at
    LIMIT @most::integer
    FOR UPDATE SKIP LOCKED
)
DELETE FROM oauth_approvals USING due WHERE oauth_approvals.proof_hash = due.proof_hash;

-- name: CountActiveOAuthConnections :one
SELECT count(*) FROM oauth_connections c
JOIN members m ON m.id = c.member_id AND m.deleted_at IS NULL
WHERE c.member_id = @member_id AND c.revoked_at IS NULL AND c.refresh_expires_at > @now::timestamptz;

-- name: CountRecentOAuthConnections :one
-- Those a member approved at or after @since, ended or not.
SELECT count(*) FROM oauth_connections c
JOIN members m ON m.id = c.member_id AND m.deleted_at IS NULL
WHERE c.member_id = @member_id AND c.created_at >= @since::timestamptz;

-- name: CreateOAuthConnection :exec
INSERT INTO oauth_connections (id, member_id, client_id, client_name, client_site, access, tools,
    family_hash, refresh_hash, refresh_expires_at, access_hash, access_expires_at, created_at, expires_at)
VALUES (@id, @member_id, @client_id, @client_name, sqlc.narg(client_site), @access, @tools::text[],
    @family_hash, @refresh_hash, @refresh_expires_at, @access_hash, @access_expires_at, @created_at, @expires_at);

-- name: ListOAuthConnections :many
SELECT c.id, c.member_id, c.client_name, c.client_site, c.access, c.created_at, c.last_used_at
FROM oauth_connections c
JOIN members m ON m.id = c.member_id AND m.deleted_at IS NULL
WHERE c.member_id = @member_id AND c.revoked_at IS NULL AND c.refresh_expires_at > @now::timestamptz
ORDER BY c.created_at DESC, c.id DESC
LIMIT @max_rows::integer;

-- name: OwnsOAuthConnection :one
SELECT EXISTS (SELECT 1 FROM oauth_connections c
    JOIN members m ON m.id = c.member_id AND m.deleted_at IS NULL
    WHERE c.member_id = @member_id AND c.id = @id);

-- name: EndOAuthConnection :execrows
UPDATE oauth_connections SET revoked_at = @at::timestamptz WHERE member_id = @member_id AND id = @id AND revoked_at IS NULL;

-- name: GetOAuthConnectionByFamily :one
SELECT c.id, c.member_id, c.client_id, c.access, c.refresh_hash, c.refresh_expires_at, c.used_refresh_hash, c.rotation_salt, c.rotated_at,
    c.access_expires_at, c.expires_at, c.revoked_at
FROM oauth_connections c
JOIN members m ON m.id = c.member_id AND m.deleted_at IS NULL
WHERE c.family_hash = $1;

-- name: RotateOAuthTokens :execrows
-- Of two requests with one refresh token, a single one finds it the current one.
UPDATE oauth_connections SET refresh_hash = @refresh_hash, refresh_expires_at = @refresh_expires_at,
    used_refresh_hash = @used_refresh_hash::bytea, rotation_salt = @rotation_salt::bytea, rotated_at = @rotated_at::timestamptz,
    access_hash = @access_hash, access_expires_at = @access_expires_at
WHERE id = @id AND refresh_hash = @used_refresh_hash::bytea AND revoked_at IS NULL;

-- name: GetOAuthConnectionByAccess :one
SELECT c.id, c.member_id, c.client_id, c.access, c.tools, c.access_expires_at, c.last_used_at, c.revoked_at
FROM oauth_connections c
JOIN members m ON m.id = c.member_id AND m.deleted_at IS NULL
WHERE c.access_hash = $1;

-- name: TouchOAuthConnection :exec
-- Records that it was used at @at, unless that was recorded less than an hour
-- before (@used_before).
UPDATE oauth_connections SET last_used_at = @at::timestamptz
WHERE id = @id AND revoked_at IS NULL
    AND (last_used_at IS NULL OR last_used_at < @used_before::timestamptz);

-- name: DeleteOAuthConnectionsOfMember :exec
-- For a member who is removed. With the approvals they came from.
DELETE FROM oauth_connections WHERE member_id = $1;
