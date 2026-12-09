-- Changes to who belongs to a household. These run only inside the
-- transactor's household transaction.

-- name: LockMembers :exec
-- Serialises additions to the household so its headcount and choice of
-- colour are consistent with concurrent invites and joins.
SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.members:' || $1::text, 0));

-- name: DeleteMember :one
SELECT public.remove_member(@household_id::uuid, @id::uuid, @actor::uuid, @at::timestamptz)::boolean AS removed;

-- name: HoldMember :one
-- The row lock conflicts with removal. Once a waiting writer acquires it,
-- the live predicate is checked again against the latest row.
SELECT id FROM members WHERE household_id = $1 AND id = $2 AND deleted_at IS NULL FOR KEY SHARE;
