-- Changes to who belongs to a household (00002, 00008). These run only
-- inside the transactor's household transaction. Each one names the
-- household itself, and row-level security enforces the same rule a second
-- time.

-- name: LockMembers :exec
-- Serialises, until the transaction ends, the changes that add a person to
-- the household (an invite, a join), so that the ceiling of five people,
-- members and waiting invites together, is counted and written without
-- another such change in between, and a joining member's colour is chosen
-- from what is really free. Same pattern as LockRooms, under another key.
SELECT pg_advisory_xact_lock(hashtextextended('homeganizr.members:' || $1::text, 0));

-- name: LockTasksOfMember :exec
-- Before a member is removed: holds the rows of the tasks given to them, and
-- of the tasks they deleted (00011), which the removal writes (their
-- assignee, or who deleted them, becomes NULL), so that the
-- removal takes task rows before the member's row, the order every change to
-- tasks follows, and cannot deadlock with a member completing a task. The
-- occurrences the member acted on are written too, but not their tasks: those
-- occurrences are closed, and the only change to a closed occurrence (undo)
-- takes the household's tasks lock, which the removal holds already.
SELECT t.id FROM tasks t
WHERE t.household_id = @household_id::uuid
    AND (t.assignee_id = @member_id::uuid OR t.deleted_by = @member_id::uuid)
ORDER BY t.id
FOR UPDATE OF t;

-- name: DeleteMember :execrows
-- Their credentials and sessions go with them; their tasks and the
-- occurrences they acted on lose the reference (the foreign keys' actions).
DELETE FROM members WHERE household_id = $1 AND id = $2;

-- name: HoldMember :one
-- Before a write that names the member (an occurrence they act on, a
-- session of theirs): holds their row with the lock a foreign key check
-- takes, so that a removal under way is waited for and then seen (no row),
-- and a removal that starts later waits until this transaction ends. The
-- write itself then cannot meet a foreign key error. Taken after the task's
-- row, the order every change to tasks follows.
SELECT id FROM members WHERE household_id = $1 AND id = $2 FOR KEY SHARE;
