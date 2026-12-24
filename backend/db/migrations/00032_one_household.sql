-- +goose Up
-- A server holds one household. Every row has the same key, so the second
-- insert is refused, and one that comes while the first is not committed yet
-- waits for it.
SET LOCAL search_path = pg_catalog, pg_temp;

CREATE UNIQUE INDEX households_only_one_key ON public.households ((true));

-- Whether the household exists, asked by the first run before any household is
-- named: the application role sees no household then. The function runs as the
-- tables' owner, which the forced row-level security binds too: the policy
-- lets that role alone read the household.
CREATE POLICY households_exists_read ON public.households FOR SELECT
    TO CURRENT_USER USING (NULLIF(current_setting('app.household_id', true), '') IS NULL);

-- +goose StatementBegin
CREATE FUNCTION public.household_exists() RETURNS boolean
    LANGUAGE sql
    STABLE
    SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
AS $$
    SELECT EXISTS (SELECT FROM public.households)
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION public.household_exists() FROM PUBLIC;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NULL OR app = '' OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        RAISE EXCEPTION 'the application role does not exist: create it before migrating'
            USING ERRCODE = 'undefined_object';
    END IF;
    IF app = CURRENT_USER THEN
        RAISE EXCEPTION 'the application role must not be the role that runs the migrations'
            USING ERRCODE = 'invalid_grant_operation';
    END IF;
    EXECUTE pg_catalog.format('GRANT EXECUTE ON FUNCTION public.household_exists() TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
SET LOCAL search_path = pg_catalog, pg_temp;
DROP FUNCTION public.household_exists();
DROP POLICY households_exists_read ON public.households;
DROP INDEX public.households_only_one_key;
SET LOCAL search_path TO DEFAULT;
