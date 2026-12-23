-- Invites (00008_invites.sql). All but FindInviteByToken run only inside the
-- transactor's household transaction. Each one names the household itself
-- (the repository passes the transaction's household, never a value from a
-- service), and row-level security enforces the same rule a second time.

-- name: CreateInvite :one
INSERT INTO invites (id, household_id, token_hash, email, name, created_at, sent_at, expires_at)
VALUES (@id, @household_id, @token_hash, @email, @name, @at, @at, @expires_at)
RETURNING id, household_id, email, name, created_at, sent_at, expires_at, delivery_failed;

-- name: ListInvites :many
-- The oldest first.
SELECT id, household_id, email, name, created_at, sent_at, expires_at, delivery_failed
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
SELECT id, household_id, email, name, created_at, sent_at, expires_at, delivery_failed
FROM invites
WHERE household_id = $1 AND id = $2 AND deleted_at IS NULL;

-- name: ProposeInvitePending :one
-- Sending again: a new link beside the one in use, which keeps working until
-- the mail server accepts the email that carries the new one. The answer is
-- the invite as it stands now: the link in use, with its own end.
UPDATE invites SET next_token_hash = @token_hash, next_sent_at = @at, next_expires_at = @expires_at
WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL
RETURNING id, household_id, email, name, created_at, sent_at, expires_at, delivery_failed;

-- name: PromoteInvitePending :one
-- The mail server accepted the email of the pending link whose hash is given:
-- it takes the place of the link in use, which stops working. Nothing
-- changes when that link is no longer the pending one (a later send again
-- replaced it, or the invite was used up or withdrawn).
WITH promoted AS (
    UPDATE invites
    SET token_hash = next_token_hash, sent_at = next_sent_at, expires_at = next_expires_at,
        next_token_hash = NULL, next_sent_at = NULL, next_expires_at = NULL, delivery_failed = false
    WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL AND next_token_hash = @token_hash
    RETURNING 1
)
SELECT EXISTS (SELECT 1 FROM promoted) AS promoted;

-- name: FailInviteResend :one
-- The email of the pending link whose hash is given was not accepted: the
-- link is forgotten, the one in use was never touched, and the invite is
-- marked. It answers whether the mark changed; no row when that link is no
-- longer the pending one, and then nothing changes.
UPDATE invites AS i
SET next_token_hash = NULL, next_sent_at = NULL, next_expires_at = NULL, delivery_failed = true
FROM (
    SELECT v.id, v.delivery_failed FROM invites AS v
    WHERE v.household_id = @household_id AND v.id = @id AND v.deleted_at IS NULL AND v.next_token_hash = @token_hash
    FOR UPDATE
) AS held
WHERE i.id = held.id
RETURNING (NOT held.delivery_failed)::boolean AS marked;

-- name: FailInviteSend :execrows
-- The email of a first invite, whose link hash is given, was not accepted.
-- Marked only while that link is still the invite's and no later send is
-- waiting for its answer; no row is written when nothing changes.
UPDATE invites SET delivery_failed = true
WHERE household_id = @household_id AND id = @id AND deleted_at IS NULL
    AND token_hash = @token_hash AND next_token_hash IS NULL AND NOT delivery_failed;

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
       (CASE WHEN token_hash = $1 THEN expires_at ELSE next_expires_at END)::timestamptz AS expires_at,
       delivery_failed
FROM invites
WHERE (token_hash = $1 OR next_token_hash = $1) AND deleted_at IS NULL;
