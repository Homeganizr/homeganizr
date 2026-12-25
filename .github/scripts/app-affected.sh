#!/bin/sh
# Decides whether a change can affect the Flutter app, so that the ci workflow runs the `app` and `app-android` jobs.
#
# Reads the changed paths, one per line, on standard input, as docs-only.sh does (`git diff --no-renames --name-only`).
# Prints exactly one word on standard output: "app" or "not-app". The reason goes to standard error.
#
# The app is affected when ANY path is one of
#   app/**, or what the app is generated from: api/openapi.yaml
#   what one of its tests reads: the list of the agent tools, backend/internal/toolcatalog/**, and the sources of the
#   icons, assets/**
#   what it is built with: mise.toml, mise.lock
#   what runs the job: .github/** (this workflow, its scripts and the composite action)
# It fails towards running the job: no paths at all, a path that git had to quote (odd characters), an absolute path or
# one with "..", all mean "app".
#
# Run it locally:  git diff --no-renames --name-only origin/main...HEAD | sh .github/scripts/app-affected.sh

total=0
while IFS= read -r path || [ -n "$path" ]; do
  total=$((total + 1))
  case $path in
    '' | '"'* | *'\'* | /* | ../* | */../* | */..)
      echo "app: unusual path: $path" >&2
      echo app
      exit 0
      ;;
    app/* | app | api/openapi.yaml | backend/internal/toolcatalog/* | assets/* | mise.toml | mise.lock | .github/*)
      echo "app: $path" >&2
      echo app
      exit 0
      ;;
  esac
done

if [ "$total" -eq 0 ]; then
  echo "app: no changed files listed" >&2
  echo app
  exit 0
fi

echo "not-app: none of the $total changed paths belongs to the Flutter app" >&2
echo not-app
