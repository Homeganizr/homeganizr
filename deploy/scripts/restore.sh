#!/bin/bash
# Restores one dump from the backup folder into the EMPTY database of a fresh
# stack. Run it through compose, with PostgreSQL started alone (see the
# commands at the top of compose.yaml):
#
#   docker compose up -d postgres
#   docker compose --profile restore run --rm restore homeganizr-20261222T033000Z.dump
#   docker compose up -d
#
# It refuses a database that already has anything in it, which includes one the
# migration run has already migrated: restoring over data is not what this does.
#
# It connects as the bootstrap superuser, as the backup does. Everything in the
# dump keeps its owner (the migration role) and its grants (the application
# role); both roles were made by the init script of the fresh stack under the
# same names. The restore is one transaction: it is all of the dump or nothing.
# No trigger fires while rows are loaded: pg_restore creates them after the data.
set -uo pipefail

backup_dir=/backups
database=${PGDATABASE:-homeganizr}

fail() {
  echo "restore: $*" >&2
  exit 1
}

[ $# -eq 1 ] || fail "usage: restore <dump file name in the backup folder>"
name=$1
case "$name" in
  */* | .*) fail "give the file name only, not a path: the file must be in the backup folder" ;;
esac
file="$backup_dir/$name"
[ -f "$file" ] || fail "no such dump: $name"
pg_restore --list "$file" >/dev/null || fail "$name is not a readable pg_dump archive"

objects=$(psql --no-password --dbname="$database" --tuples-only --no-align --command="
  SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p', 'v', 'm', 'S', 'f')") ||
  fail "cannot read the database $database"
[ "$objects" -eq 0 ] || fail "the database $database is not empty ($objects objects in schema public). Restore into a fresh stack, before the first 'docker compose up -d' has run the migrations"

echo "restore: restoring $name into $database"
pg_restore --no-password --exit-on-error --single-transaction --dbname="$database" "$file" ||
  fail "pg_restore failed; nothing was restored"

households=$(psql --no-password --dbname="$database" --tuples-only --no-align --command='SELECT count(*) FROM public.households') ||
  fail "restored, but cannot count the households"
echo "restore: done, $households households. Start the rest of the stack: docker compose up -d"
