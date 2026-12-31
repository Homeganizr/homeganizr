-- The household of a demo server: how it is told from any other, and how it
-- goes back to how it began.

-- name: LockDemo :exec
-- Makes the resets of several servers take turns, until the transaction ends.
SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.demo', 0));

-- name: GetDemoSeededAt :one
-- NULL for a household that is not a demo's.
SELECT demo_seeded_at FROM household;

-- name: CreateDemoHousehold :exec
INSERT INTO household (time_zone, created_at, roll_forward_at, demo_seeded_at)
VALUES (@time_zone, @seeded_at, @seeded_at, @seeded_at::timestamptz);

-- name: EraseDemoHousehold :exec
SELECT demo_erase_household();

-- name: AllowDemoResetTime :exec
-- A demo that was used a lot takes longer to erase than one statement of a
-- request may. For this transaction only.
SELECT set_config('statement_timeout', '120s', true);
