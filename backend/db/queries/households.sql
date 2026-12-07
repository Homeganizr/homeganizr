-- Household data. These run only inside the transactor's household
-- transaction. Each one names the household itself (the repository passes
-- the transaction's household, never a value from a service), and
-- row-level security enforces the same rule a second time.

-- name: CreateHousehold :exec
-- A new household's tasks are due to be brought up to date as soon as it
-- exists, by the app's clock (00009).
INSERT INTO households (id, time_zone, created_at, roll_forward_at) VALUES ($1, $2, $3, $3);

-- name: GetHousehold :one
SELECT id, time_zone, created_at FROM households WHERE id = $1;

-- name: SetRollForwardAt :exec
-- When the household's tasks are next to be brought up to date (00009). It
-- never moves back: two instances finishing the same household with clocks a
-- little apart leave the later time. It is never more than four days ahead
-- of the database's clock either (a day starts at most about 26 hours
-- ahead): a value written by a clock far ahead, or a wrong one, heals at the
-- next write instead of hiding the household from the job until then.
UPDATE households
SET roll_forward_at = LEAST(GREATEST(roll_forward_at, @at::timestamptz), statement_timestamp() + interval '4 days')
WHERE id = @id;

-- name: LockRollForward :exec
-- Lets one caller at a time bring the household's tasks up to date (the
-- roll-forward job, or Now), until the transaction ends; another waits for
-- it, then finds nothing left to do. Same pattern as LockTasks, under
-- another key. The holder takes task rows after it, one at a time, and no
-- one takes it while holding another lock.
SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.roll_forward:' || $1::text, 0));

-- name: HouseholdsToRollForward :many
-- Identity transaction, across households: through the owner's function,
-- which gives only the ids of households that are due by the database's
-- clock (00009), at most 1000.
SELECT id::uuid AS id FROM public.households_to_roll_forward() AS id;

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
