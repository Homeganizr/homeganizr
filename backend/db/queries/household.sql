-- The household: one row, or none before the first run.

-- name: HouseholdExists :one
SELECT EXISTS (SELECT 1 FROM household);

-- name: CreateHousehold :exec
-- Its tasks are due to be brought up to date as soon as it exists.
INSERT INTO household (time_zone, created_at, roll_forward_at) VALUES ($1, $2, $2);

-- name: GetHousehold :one
SELECT time_zone, created_at FROM household;

-- name: HoldHousehold :one
-- Holds the row FOR SHARE until the end of the transaction. A change of the
-- time zone writes that row, so it waits for the holder, and the other way
-- round. A member who joins holds it before the insert, so a change of the
-- time zone either sees the new member (its trigger adds one to the member's
-- version) or is already committed when the join reads the household (the
-- join's Me shows the new zone).
SELECT time_zone FROM household FOR SHARE;

-- name: IsRollForwardDue :one
SELECT EXISTS (SELECT 1 FROM household WHERE roll_forward_at <= @now);

-- name: SetRollForwardAt :execrows
-- When the tasks are next to be brought up to date: the next day start, as
-- worked out in the time zone given. It writes only while the household still
-- has that zone: when the owner changed it meanwhile the household stays due,
-- and the time is worked out again.
UPDATE household SET roll_forward_at = @at WHERE time_zone = @time_zone;

-- name: PutOffRollForward :exec
UPDATE household SET roll_forward_at = @at;

-- name: SetHouseholdTimeZone :exec
-- The owner's change of time zone, with the tasks due to be brought up to
-- date at once: the day it is may have changed. Both are written together, so
-- no reader sees one without the other.
UPDATE household SET time_zone = @time_zone, roll_forward_at = @now;
