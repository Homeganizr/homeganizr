#!/bin/sh
# Runs once, when the PostgreSQL volume is first created: the postgres image runs
# every file of /docker-entrypoint-initdb.d on an empty data directory, as the
# bootstrap superuser, and never again. This follows "Database users" in
# docs/deployment.md:
#
#   homeganizr_owner  the migration role. Owns the database. Not a superuser,
#                     no BYPASSRLS, cannot create roles or databases, cannot
#                     replicate. `homeganizr migrate` connects as it.
#   homeganizr_app    the application role. Owns nothing, same limits as above.
#                     `homeganizr serve` connects as it. Migrations grant it
#                     its rights on each table.
#
# The passwords come from the container's environment, which compose fills
# from deploy/.env. The names are fixed on purpose: compose.yaml spells them in
# the connection settings of the migration run and the app.
set -eu

owner_user=homeganizr_owner
app_user=homeganizr_app
database=homeganizr

# The passwords are put in connection URLs, so they must be URL-safe. The
# preflight service checks the same thing on every start; this is the second
# line, for the one moment that cannot be repeated.
for name in POSTGRES_PASSWORD POSTGRES_OWNER_PASSWORD POSTGRES_APP_PASSWORD; do
  value=$(printenv "$name" || true)
  case "$value" in
    '' | *[!A-Za-z0-9._~-]*)
      echo "init: $name must only hold letters, digits and . _ ~ - (for example the output of: openssl rand -hex 32)" >&2
      exit 1
      ;;
  esac
  if [ "${#value}" -lt 32 ]; then
    echo "init: $name must be at least 32 characters long (for example the output of: openssl rand -hex 32)" >&2
    exit 1
  fi
done

# One password for two roles would let the application log in as the other one
# (the superuser, if it is that one): they must all differ.
if [ "$POSTGRES_PASSWORD" = "$POSTGRES_OWNER_PASSWORD" ] || [ "$POSTGRES_PASSWORD" = "$POSTGRES_APP_PASSWORD" ] || [ "$POSTGRES_OWNER_PASSWORD" = "$POSTGRES_APP_PASSWORD" ]; then
  echo "init: POSTGRES_PASSWORD, POSTGRES_OWNER_PASSWORD and POSTGRES_APP_PASSWORD must all be different" >&2
  exit 1
fi

# The statements are built with format() and run with \gexec: psql does not
# substitute variables inside a DO block or a quoted literal. Every name is
# written with %I and every password with %L. The passwords are read from the
# environment by psql itself (\getenv): they never appear in an argument, so
# no process list shows them.
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  -v owner_user="$owner_user" -v app_user="$app_user" -v database="$database" <<'EOSQL'
\getenv owner_password POSTGRES_OWNER_PASSWORD
\getenv app_password POSTGRES_APP_PASSWORD
-- A failing CREATE ROLE would otherwise log its statement, password included.
SET log_min_error_statement = panic;
SET search_path = pg_catalog, pg_temp;

SELECT format(
  'CREATE ROLE %I LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS PASSWORD %L',
  :'owner_user', :'owner_password')
\gexec

SELECT format(
  'CREATE ROLE %I LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS PASSWORD %L',
  :'app_user', :'app_password')
\gexec

SELECT format('CREATE DATABASE %I OWNER %I ENCODING ''UTF8''', :'database', :'owner_user')
\gexec

-- Only the two roles (and the superuser) may connect.
SELECT format('REVOKE CONNECT ON DATABASE %I FROM PUBLIC', :'database')
\gexec
SELECT format('GRANT CONNECT ON DATABASE %I TO %I', :'database', :'app_user')
\gexec

-- Invite redemption sends the decoded link token as a bound parameter: keep bind
-- values out of PostgreSQL's logs for the application role (docs/deployment.md,
-- "PostgreSQL logs").
SELECT format('ALTER ROLE %I SET log_parameter_max_length = 0', :'app_user')
\gexec
SELECT format('ALTER ROLE %I SET log_parameter_max_length_on_error = 0', :'app_user')
\gexec
EOSQL
