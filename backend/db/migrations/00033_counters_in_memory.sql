-- +goose Up
-- Wrong tries and requests are counted in the server's memory.
SET LOCAL search_path = pg_catalog, pg_temp;

DROP TABLE public.rate_limits;
DROP TABLE public.sign_in_throttles;

SET LOCAL search_path TO DEFAULT;

-- +goose Down
-- Both tables come back empty, as the migrations before this one left them.
SET LOCAL search_path = pg_catalog, pg_temp;

CREATE TABLE public.sign_in_throttles (
    key             bytea PRIMARY KEY CHECK (octet_length(key) = 32),
    failures        integer NOT NULL DEFAULT 0 CHECK (failures >= 0),
    level           integer NOT NULL DEFAULT 0 CHECK (level >= 0),
    blocked_until   timestamptz,
    last_failure_at timestamptz,
    counting_since  timestamptz,
    updated_at      timestamptz NOT NULL DEFAULT now(),
    protected       boolean NOT NULL DEFAULT false
);
CREATE INDEX sign_in_throttles_updated_at_idx ON public.sign_in_throttles (updated_at);
CREATE INDEX sign_in_throttles_evict_unpaused_idx ON public.sign_in_throttles (updated_at)
    WHERE NOT protected AND blocked_until IS NULL;
CREATE INDEX sign_in_throttles_evict_paused_idx ON public.sign_in_throttles (blocked_until)
    WHERE NOT protected AND blocked_until IS NOT NULL;

CREATE TABLE public.rate_limits (
    key          bytea PRIMARY KEY CHECK (octet_length(key) = 32),
    window_start timestamptz NOT NULL,
    hits         integer NOT NULL CHECK (hits >= 0),
    namespace    text NOT NULL DEFAULT '' CHECK (char_length(namespace) <= 64),
    protected    boolean NOT NULL DEFAULT false,
    ends_at      timestamptz
);
CREATE INDEX rate_limits_window_start_idx ON public.rate_limits (window_start);
CREATE INDEX rate_limits_evict_idx ON public.rate_limits (namespace, ends_at) WHERE ends_at IS NOT NULL;
CREATE INDEX rate_limits_evict_live_idx ON public.rate_limits (namespace, window_start)
    WHERE NOT protected AND ends_at IS NOT NULL;

-- +goose StatementBegin
DO $$
DECLARE
    app text := pg_catalog.current_setting('homeganizr.app_role', true);
BEGIN
    IF app IS NULL OR app = '' OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = app) THEN
        RAISE EXCEPTION 'the application role does not exist: create it before migrating'
            USING ERRCODE = 'undefined_object';
    END IF;
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT, DELETE, UPDATE (failures, level, blocked_until, last_failure_at, counting_since, updated_at, protected) ON public.sign_in_throttles TO %I', app);
    EXECUTE pg_catalog.format('GRANT SELECT, INSERT, DELETE, UPDATE (window_start, hits, ends_at) ON public.rate_limits TO %I', app);
END
$$;
-- +goose StatementEnd

SET LOCAL search_path TO DEFAULT;
