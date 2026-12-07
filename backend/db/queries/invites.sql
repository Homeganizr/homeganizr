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
WHERE household_id = $1
ORDER BY created_at, id;

-- name: CountHouseholdPeople :one
-- The room an invite needs: the household's members and invites (expired
-- ones included), and whether @email has an invite. One statement, so one
-- snapshot: a join committing meanwhile (an invite becoming a member) is
-- counted whole or not at all, never as one person fewer.
SELECT
    (SELECT count(*) FROM members WHERE members.household_id = @household_id)
    + (SELECT count(*) FROM invites WHERE invites.household_id = @household_id) AS people,
    EXISTS (SELECT 1 FROM invites WHERE invites.household_id = @household_id AND invites.email = @email) AS invited;

-- name: GetInvite :one
SELECT id, household_id, email, name, created_at, sent_at, expires_at
FROM invites
WHERE household_id = $1 AND id = $2;

-- name: RenewInvite :one
-- Sending again: a new token (the old one stops matching) and a new end.
UPDATE invites SET token_hash = @token_hash, sent_at = @at, expires_at = @expires_at
WHERE household_id = @household_id AND id = @id
RETURNING id, household_id, email, name, created_at, sent_at, expires_at;

-- name: DeleteInvite :execrows
DELETE FROM invites WHERE household_id = $1 AND id = $2;

-- name: ClaimInvite :execrows
-- Uses an invite up, once: only while its token is still the one presented
-- and its link has not run out by the server's clock (@now). Two joins with
-- one link cannot both delete it.
DELETE FROM invites
WHERE household_id = @household_id AND id = @id AND token_hash = @token_hash AND expires_at > @now::timestamptz;

-- name: FindInviteByToken :one
-- The join screen's lookup, in an identity transaction presenting the hash
-- (app.invite_token_hash): the policy shows that one row and nothing else.
SELECT id, household_id, email, name, created_at, sent_at, expires_at
FROM invites
WHERE token_hash = $1;
