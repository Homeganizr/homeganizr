#!/bin/sh
# Fails when a migration that a release has was changed, renamed or removed.
#
# A database records only the number of the migrations it ran. A change to one of them reaches new databases and no
# other: put it in a new migration file instead.
#
# Each file is compared with the FIRST release that has it, among the version tags (v1.2.3, v1.2.3-rc.1) that HEAD
# descends from: that is what the oldest databases ran. The latest release would not do. Release 0.0.2 changed the first
# migration, and the file was put back afterwards to what 0.0.1 has.
#
# It reads the files of the working tree, committed or not. No release yet: it passes, and says so. A shallow clone
# hides the tags and their commits: it fails.
#
# Run it:  mise run lint:migrations
set -eu

dir=backend/db/migrations
cd "$(git rev-parse --show-toplevel)"

if [ "$(git rev-parse --is-shallow-repository)" != false ]; then
  echo "released-migrations: this clone is shallow, so the releases cannot be read. Run: git fetch --unshallow --tags" >&2
  exit 1
fi

merged=$(git -c versionsort.suffix=- tag --merged HEAD --sort=v:refname)
releases=$(printf '%s\n' "$merged" | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' || true)
if [ -z "$releases" ]; then
  echo "released-migrations: no release tag among the ancestors of HEAD, nothing to compare."
  exit 0
fi

checked=' '
failed=0
for tag in $releases; do
  files=$(git ls-tree -r --name-only "refs/tags/$tag" -- "$dir")
  for file in $files; do
    case $checked in *" $file "*) continue ;; esac
    checked="$checked$file "
    if [ ! -f "$file" ]; then
      echo "released-migrations: $file is in release $tag and is gone. Put it back under that name: git checkout $tag -- $file" >&2
      failed=1
    elif [ "$(git hash-object "$file")" != "$(git rev-parse "refs/tags/$tag:$file")" ]; then
      echo "released-migrations: $file is not what release $tag has. Put the change in a new migration, and this file back: git checkout $tag -- $file" >&2
      failed=1
    fi
  done
done
[ "$failed" -eq 0 ] || exit 1
echo "released-migrations: the migrations of every release are unchanged."
