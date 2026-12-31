-- Invites. A withdrawn invite is kept, marked, until a member is removed: every
-- other query here leaves it out. A used one is deleted.

-- name: CreateInvite :one
INSERT INTO invites (id, token_hash, email, name, created_at, sent_at, expires_at)
VALUES (@id, @token_hash, @email, @name, @at, @at, @expires_at)
RETURNING id, email, name, created_at, sent_at, expires_at, delivery_failed;

-- name: ListInvites :many
-- The oldest first.
SELECT id, email, name, created_at, sent_at, expires_at, delivery_failed
FROM invites
WHERE deleted_at IS NULL
ORDER BY created_at, id;

-- name: CountHouseholdPeople :one
-- The room an invite needs: the household's members and invites (expired
-- ones included), and whether @email has an invite. One statement, so one
-- snapshot: a join committing meanwhile (an invite becoming a member) is
-- counted whole or not at all, never as one person fewer.
SELECT
    (SELECT count(*) FROM members WHERE members.deleted_at IS NULL)
    + (SELECT count(*) FROM invites WHERE invites.deleted_at IS NULL) AS people,
    EXISTS (SELECT 1 FROM invites WHERE invites.email = @email AND invites.deleted_at IS NULL) AS invited;

-- name: GetInvite :one
SELECT id, email, name, created_at, sent_at, expires_at, delivery_failed
FROM invites
WHERE id = $1 AND deleted_at IS NULL;

-- name: ProposeInvitePending :one
-- Sending again: a new link beside the one in use, which keeps working until
-- the mail server accepts the email that carries the new one. The answer is
-- the invite as it stands now: the link in use, with its own end.
UPDATE invites SET next_token_hash = @token_hash, next_sent_at = @at, next_expires_at = @expires_at
WHERE id = @id AND deleted_at IS NULL
RETURNING id, email, name, created_at, sent_at, expires_at, delivery_failed;

-- name: PromoteInvitePending :execrows
-- The mail server accepted the email of the pending link whose hash is given:
-- it takes the place of the link in use, which stops working. Nothing
-- changes when that link is no longer the pending one (a later send again
-- replaced it, or the invite was used up or withdrawn).
UPDATE invites
SET token_hash = next_token_hash, sent_at = next_sent_at, expires_at = next_expires_at,
    next_token_hash = NULL, next_sent_at = NULL, next_expires_at = NULL, delivery_failed = false
WHERE id = @id AND deleted_at IS NULL AND next_token_hash = @token_hash;

-- name: FailInviteResend :one
-- The email of the pending link whose hash is given was not accepted: the
-- link is forgotten, the one in use was never touched, and the invite is
-- marked. It answers whether the mark changed; no row when that link is no
-- longer the pending one, and then nothing changes.
UPDATE invites AS i
SET next_token_hash = NULL, next_sent_at = NULL, next_expires_at = NULL, delivery_failed = true
FROM (
    SELECT v.id, v.delivery_failed FROM invites AS v
    WHERE v.id = @id AND v.deleted_at IS NULL AND v.next_token_hash = @token_hash
    FOR UPDATE
) AS held
WHERE i.id = held.id
RETURNING (NOT held.delivery_failed)::boolean AS marked;

-- name: WithdrawInvite :execrows
UPDATE invites SET deleted_at = @at::timestamptz, deleted_by = @actor::uuid
WHERE id = @id AND deleted_at IS NULL;

-- name: DeleteInvitesOfMember :exec
-- For a member who is removed, before their credential goes: the invite that
-- waits at their address, and every withdrawn one. They can have changed their
-- email after they joined, so nothing says which of those was theirs.
DELETE FROM invites
WHERE deleted_at IS NOT NULL OR email = (SELECT c.email FROM credentials AS c WHERE c.member_id = $1);

-- name: UseInvite :one
-- Deletes the invite the link with this hash belongs to, and gives the end of
-- that link. Of two joins with one link, the second waits for the first and
-- then finds nothing.
DELETE FROM invites
WHERE id = @id AND deleted_at IS NULL AND (token_hash = @token_hash OR next_token_hash = @token_hash)
RETURNING (CASE WHEN token_hash = @token_hash THEN expires_at ELSE next_expires_at END)::timestamptz AS expires_at;

-- name: FindInviteByToken :one
-- The link presented is the one in use or the pending one; the end is that of
-- the link presented.
SELECT id, email, name, created_at, sent_at,
       (CASE WHEN token_hash = $1 THEN expires_at ELSE next_expires_at END)::timestamptz AS expires_at,
       delivery_failed
FROM invites
WHERE (token_hash = $1 OR next_token_hash = $1) AND deleted_at IS NULL;
