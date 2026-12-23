-- +goose Up
-- A failed invite delivery (docs/product.md, "Members and invites";
-- docs/tenancy.md, "Members and invites"). An email is sent after the answer,
-- so the owner learns that the mail server did not accept it from the invite
-- itself: the mark is set by the delivery worker when the latest "Send again"
-- of the invite is not accepted, and cleared in the statement that makes a
-- later, accepted link the invite's. A first invite's email never sets it. It
-- says nothing about whether the address has an account.
SET LOCAL search_path = pg_catalog, pg_temp;

ALTER TABLE public.invites
    ADD COLUMN delivery_failed boolean NOT NULL DEFAULT false;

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
    -- A new invite takes the column's default: no right to insert it.
    EXECUTE pg_catalog.format('GRANT SELECT (delivery_failed) ON public.invites TO %I', app);
    EXECUTE pg_catalog.format('GRANT UPDATE (delivery_failed) ON public.invites TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;

-- +goose Down
SET LOCAL search_path = pg_catalog, pg_temp;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NOT NULL AND app <> '' AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        EXECUTE pg_catalog.format('REVOKE SELECT (delivery_failed) ON public.invites FROM %I', app);
        EXECUTE pg_catalog.format('REVOKE UPDATE (delivery_failed) ON public.invites FROM %I', app);
    END IF;
END
$$;
-- +goose StatementEnd

ALTER TABLE public.invites DROP COLUMN delivery_failed;

SET LOCAL search_path TO DEFAULT;
