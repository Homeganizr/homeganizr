#!/bin/bash
# Backs up the Homeganizr database with pg_dump, and the pictures it names.
#
#   backup.sh schedule   (the service's command) wait for HOMEGANIZR_BACKUP_TIME
#                        (HH:MM, UTC), back up, and do it again every day
#   backup.sh now        back up once, print the result, exit 0 or 1
#
# It connects as the bootstrap superuser over the internal network. The
# migration role cannot do this job: forced row-level security applies to the
# owner of a table, and pg_dump refuses a table it cannot read in full.
#
# A dump is written to a hidden temporary name and renamed when it is complete
# and checked (it must hold household rows), so a failed run leaves no file
# that counts as a backup. Only after a good dump are the older ones removed,
# down to the seven newest of the names written here (homeganizr-<stamp>.dump;
# any other file in the folder is left alone), so a failing backup never costs
# the ones that exist. Every failure is one line
# starting with ERROR on the container's log, and the container turns
# unhealthy until the next good run.
#
# Pictures (kept on the volume, HOMEGANIZR_PICTURES_STORAGE=disk): the files the
# new dump names are copied to pictures/ in the backup folder, after the dump.
# A file that is there already is not copied again, and one that no dump in the
# folder names any more is removed.
#   - A picture added after the dump is in neither: the next run has it.
#   - A picture removed or replaced between the dump and the copy is named by the
#     dump, and its file may be gone. The run says how many. After a restore of
#     that dump, its place or thing shows no picture.
# Pictures in an object store are not copied: the run says so.
set -uo pipefail
umask 077

# shellcheck source=deploy/scripts/pictures.sh
. "$(dirname "$0")/pictures.sh"

backup_dir=/backups
pictures_dir=/pictures
pictures_copy="$backup_dir/pictures"
keep=7
# The names this script writes, and the only ones it counts or removes: a file the operator put here stays.
stamped='homeganizr-????????T??????Z.dump'
status_file=/tmp/backup-status
database=${PGDATABASE:-homeganizr}

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }
error() { printf '%s ERROR backup: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2; }

# Count the rows pg_dump put in the dump for one table.
rows_in_dump() {
  pg_restore --data-only --table="$2" --file=- "$1" |
    awk '/^COPY /{inside=1; next} /^\\\.$/{inside=0} inside{n++} END{print n+0}'
}

# Copy the pictures of a dump that are not in the backup folder yet.
copy_pictures() {
  local file copied=0 missing=0 total=0
  if [ "${HOMEGANIZR_PICTURES_STORAGE:-disk}" != disk ]; then
    log "the pictures are in an object store: they are NOT in this backup"
    return 0
  fi
  if ! mkdir -p "$pictures_copy" || [ ! -r "$pictures_dir" ] || [ ! -x "$pictures_dir" ]; then
    error "cannot read the pictures, or cannot write to $pictures_copy"
    return 1
  fi
  # Leftovers of a run that was killed half way.
  find "$pictures_copy" -maxdepth 1 -name '.*.partial' -delete 2>/dev/null
  if ! picture_keys "$1" >/tmp/keys || ! picture_files </tmp/keys >/tmp/files; then
    error "could not read the names of the pictures in the dump"
    return 1
  fi
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    total=$((total + 1))
    [ -e "$pictures_copy/$file" ] && continue
    if cp -- "$pictures_dir/$file" "$pictures_copy/.$file.partial" 2>/tmp/cp-error &&
      sync -- "$pictures_copy/.$file.partial" && mv -f -- "$pictures_copy/.$file.partial" "$pictures_copy/$file"; then
      copied=$((copied + 1))
    elif [ ! -e "$pictures_dir/$file" ]; then
      rm -f -- "$pictures_copy/.$file.partial"
      missing=$((missing + 1))
    else
      rm -f -- "$pictures_copy/.$file.partial"
      error "could not copy a picture: $(cat /tmp/cp-error)"
      return 1
    fi
  done </tmp/files
  log "pictures: $total files named by the dump, $copied copied now, $missing not found"
  if [ "$missing" -gt 0 ]; then
    log "WARNING pictures: $missing files were not on the volume. That is normal for a picture changed during the backup; if every run says it, files were lost"
  fi
}

# Remove the copies that no dump in the folder names any more, whoever put the dump there.
prune_pictures() {
  local dump removed=0 file
  [ -d "$pictures_copy" ] || return 0
  : >/tmp/kept
  for dump in "$backup_dir"/*.dump; do
    if ! picture_keys "$dump" >>/tmp/kept; then
      log "WARNING pictures: cannot read $(basename "$dump"), so no old picture was removed"
      return 0
    fi
  done
  picture_files </tmp/kept | sort -u >/tmp/kept-files
  while IFS= read -r file; do
    rm -f -- "$pictures_copy/$file" || return 1
    removed=$((removed + 1))
  done < <(find "$pictures_copy" -maxdepth 1 -type f -name '*-*.jpg' -printf '%f\n' | sort | comm -23 - /tmp/kept-files)
  if [ "$removed" -gt 0 ]; then log "pictures: removed $removed files that no dump names any more"; fi
}

run_backup() {
  local stamp final tmp in_dump contents
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  final="$backup_dir/homeganizr-$stamp.dump"
  tmp="$backup_dir/.homeganizr-$stamp.$$.partial"

  # Leftovers of a run that was killed half way.
  find "$backup_dir" -maxdepth 1 -name '.homeganizr-*.partial' -mmin +120 -delete 2>/dev/null

  log "backup started: $(basename "$final")"
  if ! pg_dump --format=custom --no-password --dbname="$database" --file="$tmp"; then
    error "pg_dump failed"
    rm -f "$tmp"
    return 1
  fi

  # The dump must be a readable archive that has the households table's data.
  # (Into a variable first: grep -q ending early would make pg_restore fail on a closed pipe.)
  if ! contents=$(pg_restore --list "$tmp"); then
    error "the dump cannot be read back"
    rm -f "$tmp"
    return 1
  fi
  if ! grep -q ' TABLE DATA public households ' <<<"$contents"; then
    error "the dump does not hold the data of the households table (is the database migrated?)"
    rm -f "$tmp"
    return 1
  fi
  # A dump with no household rows is a failed backup, whatever the live table holds: it is what a role under
  # row-level security produces, and what a database that lost its households produces. Accepting it would let
  # seven such nights rotate away every dump that still has them. (On a stack with no household yet this fails
  # too, and the container stays unhealthy until the first household exists.)
  if ! in_dump=$(rows_in_dump "$tmp" households); then
    error "could not read the dump back"
    rm -f "$tmp"
    return 1
  fi
  if [ "$in_dump" -eq 0 ]; then
    error "the dump has no household rows: it is not a backup, and no older dump was removed"
    rm -f "$tmp"
    return 1
  fi

  if ! sync -- "$tmp" || ! mv -f -- "$tmp" "$final"; then
    error "could not write $final"
    rm -f "$tmp"
    return 1
  fi

  # Without its pictures the new dump is worth less than the old ones: they all stay.
  copy_pictures "$final" || return 1

  # Keep the newest ones. The names sort by time.
  local old=() name
  mapfile -t old < <(find "$backup_dir" -maxdepth 1 -name "$stamped" -printf '%f\n' | sort -r | tail -n +"$((keep + 1))")
  for name in "${old[@]}"; do
    if rm -f -- "$backup_dir/$name"; then
      log "removed the old dump $name"
    else
      error "could not remove the old dump $name"
      return 1
    fi
  done

  if ! prune_pictures; then
    error "could not remove the old pictures"
    return 1
  fi

  log "backup done: $(basename "$final") ($in_dump households, $(stat -c %s "$final") bytes), $(find "$backup_dir" -maxdepth 1 -name "$stamped" | wc -l) kept"
}

run_and_record() {
  if run_backup; then
    echo ok >"$status_file"
    return 0
  fi
  echo failed >"$status_file"
  return 1
}

seconds_until() {
  local now target
  now=$(date -u +%s)
  target=$(date -u -d "today $1" +%s) || return 1
  if [ "$target" -le "$now" ]; then
    target=$((target + 86400))
  fi
  echo $((target - now))
}

case "${1:-}" in
  now)
    run_and_record
    ;;
  schedule)
    time_of_day=${HOMEGANIZR_BACKUP_TIME:-}
    if ! [[ $time_of_day =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; then
      error "HOMEGANIZR_BACKUP_TIME must be a time of day such as 03:30 (UTC), got '$time_of_day'"
      exit 1
    fi
    if [ ! -w "$backup_dir" ]; then
      error "$backup_dir is not writable by this container (uid $(id -u)): on the host, chown 999:999 the backup folder"
      exit 1
    fi
    echo ok >"$status_file"
    # A night is skipped when this container was down at the set time. Say how old the newest dump is.
    newest=$(find "$backup_dir" -maxdepth 1 -name "$stamped" -printf '%f\n' | sort | tail -n 1)
    log "newest dump in the folder: ${newest:-none}"
    trap 'log "stopping"; exit 0' TERM INT
    while true; do
      wait_seconds=$(seconds_until "$time_of_day") || { error "cannot compute the next run"; exit 1; }
      log "next backup at $time_of_day UTC, in ${wait_seconds}s"
      sleep "$wait_seconds" &
      wait $!
      run_and_record || true
    done
    ;;
  *)
    echo "usage: backup.sh schedule|now" >&2
    exit 2
    ;;
esac
