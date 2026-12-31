-- Changes of email that wait for their link to be opened, one for each member
-- at most.

-- name: PutEmailChange :exec
-- Takes the place of the member's earlier one, whose link stops working.
INSERT INTO email_changes (member_id, token_hash, email, created_at, expires_at) VALUES ($1, $2, $3, $4, $5)
ON CONFLICT (member_id) DO UPDATE
SET token_hash = excluded.token_hash, email = excluded.email, created_at = excluded.created_at, expires_at = excluded.expires_at;

-- name: GetEmailChange :one
SELECT member_id, email, expires_at FROM email_changes WHERE member_id = $1;

-- name: GetEmailChangeByToken :one
SELECT member_id, email, expires_at FROM email_changes WHERE token_hash = $1;

-- name: UseEmailChange :one
-- Deletes the member's change with this link and gives what it asked for. Of
-- two uses of one link, the second waits for the first and then finds nothing.
DELETE FROM email_changes WHERE member_id = @member_id AND token_hash = @token_hash
RETURNING member_id, email, expires_at;

-- name: DeleteEmailChange :execrows
DELETE FROM email_changes WHERE member_id = $1;

-- name: DeleteEmailChangesOfMember :exec
-- For a member who is removed, before their credential goes: their own change,
-- and one to their address that another member asked for, whose link could not
-- work while the address was taken.
DELETE FROM email_changes
WHERE email_changes.member_id = $1 OR email = (SELECT c.email FROM credentials AS c WHERE c.member_id = $1);

-- name: DeleteExpiredEmailChanges :execrows
-- At most @most changes that have run out. It passes over those another
-- transaction holds, so it never waits.
WITH due AS (
    SELECT c.member_id FROM email_changes c
    WHERE c.expires_at <= @now
    ORDER BY c.expires_at
    LIMIT @most::integer
    FOR UPDATE SKIP LOCKED
)
DELETE FROM email_changes USING due WHERE email_changes.member_id = due.member_id;
