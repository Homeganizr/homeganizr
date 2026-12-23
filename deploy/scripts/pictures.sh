# What backup.sh and restore.sh share about the pictures. Read by both, not run.
#
# On the volume each picture is two files, named after the key its row holds:
# <key>-large.jpg and <key>-small.jpg. A file never changes once it is there: a
# new picture gets a new key. So one copy of a file serves every dump that names it.
# shellcheck shell=bash

# Prints the keys of the pictures in a dump, one a line. A dump made before the
# app had pictures has none. A key is part of a path here: anything else is left out.
picture_keys() {
  pg_restore --data-only --table=pictures --file=- "$1" | awk -F '\t' '
    /^COPY public\.pictures \(/ {
      columns = $0
      sub(/^[^(]*\(/, "", columns)
      sub(/\).*$/, "", columns)
      n = split(columns, name, /, */)
      for (i = 1; i <= n; i++) if (name[i] == "storage_key") key = i
      next
    }
    /^\\\.$/ { key = 0 }
    key && length($key) == 32 && $key !~ /[^0-9a-f]/ { print $key }'
}

# Prints the names of the files of the keys read from the input.
picture_files() { sed -E 's/(.*)/\1-large.jpg\n\1-small.jpg/'; }
