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
#
# The pictures the dump names come from pictures/ in the backup folder. They go
# first: if that fails, the database is still empty and the same command can run
# again. One that is not in the backup is counted; its place or thing shows no
# picture. The app's group may write the files, so that the app can erase them.
set -uo pipefail

# shellcheck source=deploy/scripts/pictures.sh
. "$(dirname "$0")/pictures.sh"

backup_dir=/backups
pictures_dir=/pictures
app_group=65532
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

if [ "${HOMEGANIZR_PICTURES_STORAGE:-disk}" = disk ]; then
  [ -w "$pictures_dir" ] || fail "the volume of the pictures is not writable"
  if ! picture_keys "$file" >/tmp/keys || ! picture_files </tmp/keys >/tmp/files; then
    fail "could not read the names of the pictures in the dump"
  fi
  restored=0
  missing=0
  while IFS= read -r picture; do
    [ -n "$picture" ] || continue
    if [ ! -f "$backup_dir/pictures/$picture" ]; then
      missing=$((missing + 1))
      continue
    fi
    install -m 0660 -g "$app_group" -- "$backup_dir/pictures/$picture" "$pictures_dir/$picture" ||
      fail "could not write a picture; the database was not touched"
    restored=$((restored + 1))
  done </tmp/files
  sync -f "$pictures_dir"
  echo "restore: $restored picture files restored, $missing not in the backup"
else
  echo "restore: the pictures are in an object store: this restores the database only"
fi

echo "restore: restoring $name into $database"
pg_restore --no-password --exit-on-error --single-transaction --dbname="$database" "$file" ||
  fail "pg_restore failed; nothing was restored"

members=$(psql --no-password --dbname="$database" --tuples-only --no-align --command='SELECT count(*) FROM public.members WHERE deleted_at IS NULL') ||
  fail "restored, but cannot count the members"
echo "restore: done, a household of $members members. Start the rest of the stack: docker compose up -d"
