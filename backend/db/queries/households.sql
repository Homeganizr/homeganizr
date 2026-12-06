-- Household data. These run only inside the transactor's household
-- transaction. Each one names the household itself (the repository passes
-- the transaction's household, never a value from a service), and
-- row-level security enforces the same rule a second time.

-- name: CreateHousehold :exec
INSERT INTO households (id, time_zone, created_at) VALUES ($1, $2, $3);

-- name: GetHousehold :one
SELECT id, time_zone, created_at FROM households WHERE id = $1;

-- name: CreateMember :exec
INSERT INTO members (id, household_id, name, colour, language, owner, created_at, updated_at)
VALUES ($1, $2, $3, $4, $5, $6, $7, $7);

-- name: GetMember :one
SELECT id, household_id, name, colour, language, owner, created_at, updated_at
FROM members
WHERE household_id = $1 AND id = $2;

-- name: UpdateMemberLanguage :one
UPDATE members SET language = $3, updated_at = $4
WHERE household_id = $1 AND id = $2
RETURNING id, household_id, name, colour, language, owner, created_at, updated_at;

-- name: ListMembers :many
-- The oldest first.
SELECT id, household_id, name, colour, language, owner, created_at, updated_at
FROM members
WHERE household_id = $1
ORDER BY created_at, id;
