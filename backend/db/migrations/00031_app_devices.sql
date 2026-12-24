-- +goose NO TRANSACTION
-- +goose Up
-- The phone app is a family of its own in a member's devices
-- (docs/product.md, "Devices"): devices.browser may hold 'app'.
--
-- Sign-ins and renewals write this table all the time, so the check is
-- replaced in two steps. The first swaps it without looking at the rows: it
-- needs ACCESS EXCLUSIVE, for a moment only. The second reads the rows under a
-- lock that lets reads and writes go on. Between the two the new check already
-- holds for every row written. No transaction around them, or the first lock
-- would last until the end of the second step. Both can run again after a
-- failure.
ALTER TABLE public.devices
    DROP CONSTRAINT IF EXISTS devices_browser_check,
    ADD CONSTRAINT devices_browser_check
        CHECK (browser IN ('firefox', 'chrome', 'safari', 'edge', 'app', 'other')) NOT VALID;
ALTER TABLE public.devices VALIDATE CONSTRAINT devices_browser_check;

-- +goose Down
-- A device of the app becomes 'other', which is what the previous version
-- calls it at its next sign-in. It stays signed in and remembered. Only the
-- word is lost, and the app gets it back at the first sign-in after the
-- migration is applied again.
--
-- One statement, so one transaction: the owner is bound by row-level security,
-- and a trigger lets nobody change a device's browser outside a household.
-- Both are lifted for the update, under a lock that nobody can look past, and
-- put back before it is released.
-- +goose StatementBegin
DO $$
BEGIN
    ALTER TABLE public.devices
        NO FORCE ROW LEVEL SECURITY,
        DISABLE TRIGGER devices_identity_update_limits;
    UPDATE public.devices SET browser = 'other' WHERE browser = 'app';
    ALTER TABLE public.devices
        ENABLE TRIGGER devices_identity_update_limits,
        FORCE ROW LEVEL SECURITY,
        DROP CONSTRAINT devices_browser_check,
        ADD CONSTRAINT devices_browser_check
            CHECK (browser IN ('firefox', 'chrome', 'safari', 'edge', 'other'));
END
$$;
-- +goose StatementEnd
