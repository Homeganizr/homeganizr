#!/bin/sh
# Runs once, when the development database is first created (the postgres
# image runs /docker-entrypoint-initdb.d on an empty data directory). It
# creates the application role; `mise run db:up` runs the same script on an
# existing database, so a checkout whose volume predates it gets the role too.
set -eu
psql -v ON_ERROR_STOP=1 \
  --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  -v app_user="$POSTGRES_APP_USER" -v app_password="$POSTGRES_APP_PASSWORD" \
  -f /homeganizr/app-role.sql
