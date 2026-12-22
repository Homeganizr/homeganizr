-- Invites (00008_invites.sql). All but FindInviteByToken run only inside the
-- transactor's household transaction. Each one names the household itself
-- (the repository passes the transaction's household, never a value from a
-- service), and row-level security enforces the same rule a second time.

-- name: CreateInvite :one
INSERT INTO invites (id, household_id, token_hash, email, name, created_at, sent_at, expires_at)
VALUES (@id, @household_id, @token_hash, @email, @name, @at, @at, @expires_at)
RETURNING id, household_id, email, name, created_at, sent_at, expires_at;

-- name: ListInvites :many
-- The oldest first.
SELECT id, household_id, email, name, created_at, sent_at, expires_at
FROM invites
WHERE household_id = $1 AND deleted_at IS NULL
ORDER BY created_at, id;

-- name: CountHouseholdPeople :one
-- The room an invite needs: the household's members and invites (expired
-- ones included), and whether @email has an invite. One statement, so one
-- snapshot: a join committing meanwhile (an invite becoming a member) is
-- counted whole or not at all, never as one person fewer.
SELECT
    (SELECT count(*) FROM members WHERE members.household_id = @household_id AND members.deleted_at IS NULL)
    + (SELECT count(*) FROM invites WHERE invites.household_id = @household_id AND invites.deleted_at IS NULL) AS people,
    EXISTS (SELECT 1 FROM invites WHERE invites.household_id = @household_id AND invites.email = @email AND invites.deleted_at IS NULL) AS invited;

-- name: GetInvite :one
SELECT id, household_id, email, name, created_at, sent_at, expires_at
FROM invites
WHERE household_id = $1 AND id = $2 AND deleted_at IS NULL;

-- name: ProposeInvitePending :one
-- Sending again: a new link beside the one in use, which keeps working until
-- the mail server accepts the email that carries the new one. The answer is
-- the invite as it will be once the new link has taken its place.
UPDATE invites SET next_token_hash = @token_hash, next_sent_at = @at, next_expires_at = @expires_at
WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL
RETURNING id, household_id, email, name, created_at, next_sent_at::timestamptz AS sent_at, next_expires_at::timestamptz AS expires_at;

-- name: PromoteInvitePending :one
-- The mail server accepted the email of the pending link whose hash is given:
-- it takes the place of the link in use, which stops working. Nothing
-- changes when that link is no longer the pending one (a later send again
-- replaced it, or the invite was used up or withdrawn).
WITH promoted AS (
    UPDATE invites
    SET token_hash = next_token_hash, sent_at = next_sent_at, expires_at = next_expires_at,
        next_token_hash = NULL, next_sent_at = NULL, next_expires_at = NULL
    WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL AND next_token_hash = @token_hash
    RETURNING 1
)
SELECT EXISTS (SELECT 1 FROM promoted) AS promoted;

-- name: DropInvitePending :exec
-- The email of the pending link whose hash is given was not accepted: the
-- link is forgotten, and the one in use was never touched.
UPDATE invites
SET next_token_hash = NULL, next_sent_at = NULL, next_expires_at = NULL
WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL AND next_token_hash = @token_hash;

-- name: DeleteInvite :one
SELECT public.withdraw_invite(@household_id::uuid, @id::uuid, @actor::uuid, @at::timestamptz)::boolean AS removed;

-- name: ClaimInvite :one
-- The database hashes the presented proof and checks expiry after locking
-- the live invite. Two joins with one link cannot both delete it.
SELECT public.claim_invite(@household_id::uuid, @id::uuid, @proof::bytea)::boolean AS claimed;

-- name: FindInviteByToken :one
-- The join screen's lookup, in an identity transaction presenting the hash
-- (app.invite_token_hash): the policy shows that one row and nothing else.
-- The link presented is the one in use or the pending one; the end is that of
-- the link presented.
SELECT id, household_id, email, name, created_at, sent_at,
       (CASE WHEN token_hash = $1 THEN expires_at ELSE next_expires_at END)::timestamptz AS expires_at
FROM invites
WHERE (token_hash = $1 OR next_token_hash = $1) AND deleted_at IS NULL;
