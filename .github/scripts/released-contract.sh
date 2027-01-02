#!/bin/sh
# Fails when api/openapi.yaml has a change that breaks a released app or a released server.
#
# Servers and phones are updated at different times: an installed app must work with a newer server, and a new app with a
# released server. So the contract is compared with the one of the newest release, among the version tags (v1.2.3,
# v1.2.3-rc.1) that HEAD descends from.
#
# oasdiff compares them. api/contract-levels.txt says where this project is stricter or milder than oasdiff is by
# default (that file cannot hold comments):
#   ERR   a success status that the app was not built with is an error to it;
#   ERR   a field that an answer always has from now on (also: that is never null from now on) is missing from the answers
#         of a released server, and the app refuses such an answer;
#   ERR   a field removed from a request (a released app still sends it) or from an answer, a header removed from an
#         answer, and any change of a type;
#   ERR   a change that takes a kind of answer or of live message away, or tells the kinds apart in another way;
#   ERR   a removal after a deprecation: installed apps do not read deprecations;
#   INFO  a new enum value in an answer: the app keeps values it does not know.
# The app also keeps a new kind in an answer that already had kinds (a oneOf with a discriminator). oasdiff gives that
# the same rule as one shape that becomes a oneOf, which breaks the app, so known_kinds below tells them apart.
# A new optional field on a closed shape (additionalProperties: false) stays what it is to oasdiff, an error: installed
# apps refuse a field they do not know there.
#
# No path refers to the live messages (WSMessage), so oasdiff would not look at them. Both copies that it compares get a
# made-up operation that answers with one: GET /live-message.
#
# A break that the owner accepted is a line of api/accepted-breaks.md, under the release it is measured against.
#
# It reads the files of the working tree, committed or not. No release yet: it passes, and says so. A shallow clone
# hides the tags and their commits: it fails.
#
# Run it:  mise run lint:contract
set -eu

contract=api/openapi.yaml
accepted=api/accepted-breaks.md
levels=api/contract-levels.txt
cd "$(git rev-parse --show-toplevel)"

fail() {
  echo "released-contract: $1" >&2
  exit 1
}

[ "$(git rev-parse --is-shallow-repository)" = false ] ||
  fail "this clone is shallow, so the releases cannot be read. Run: git fetch --unshallow --tags"

tag=$(git -c versionsort.suffix=- tag --merged HEAD --sort=v:refname |
  grep -E '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' | tail -n 1)
if [ -z "$tag" ]; then
  echo "released-contract: no release tag among the ancestors of HEAD, nothing to compare."
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Asked from $work, where the comparison runs: a shim of mise finds no version there, and ends as a broken contract does.
(cd "$work" && oasdiff --version) > /dev/null 2>&1 ||
  fail "the tool oasdiff is not available here, so nothing was compared. Run: mise run lint:contract"

# The copy of a contract that is compared: standard input, with the made-up operation as the first path.
with_live_messages() {
  awk '
    { print }
    /^paths:[ \t]*$/ {
      found++
      print "  /live-message: {get: {responses: {\"200\": {description: A live message, content: {application/json: {schema: {$ref: \"#/components/schemas/WSMessage\"}}}}}}}"
    }
    END { if (found != 1) exit 1 }
  '
}

git show "refs/tags/$tag:$contract" > "$work/released.txt" || fail "release $tag has no $contract."
with_live_messages < "$work/released.txt" > "$work/released.yaml" || fail "no line 'paths:' in the $contract of $tag."
with_live_messages < "$contract" > "$work/changed.yaml" || fail "no line 'paths:' in $contract."
cp "$levels" "$work/levels"

# Only the lines under the heading of this release count: an old acceptance must not hide a later break.
awk -v heading="## Since $tag" '
  { sub(/[ \t\r]+$/, "") }
  /^## / { inside = ($0 == heading); next }
  inside && /^- /
' "$accepted" > "$work/accepted"
if grep -vE 'Reason: .*Decided by: ' "$work/accepted" >&2; then
  fail "each line above, in $accepted, must say 'Reason: ...' and then 'Decided by: ...'."
fi

# From $work, so that the messages name short files and no configuration file of oasdiff in the repository is read.
# --flatten-allof: a field that moves between the parts of an allOf is no change.
# External references are refused: a contract is one file, and a pull request from outside must not make this read others.
compare() {
  command=$1
  shift
  (cd "$work" && oasdiff "$command" --allow-external-refs=false --flatten-allof --format singleline --color never \
    "$@" released.yaml changed.yaml) > "$work/report" 2>&1
}

# Of a list of all changes, the lines that add a kind to an answer that had kinds before: in the same place, a name was
# added to a discriminator that the release has.
known_kinds() {
  awk '
    { place = $0; sub(/^.* in API /, "", place); operation = place; sub(/ added `.*$/, "", operation) }
    /\[response-(property|body)-discriminator-mapping-added\]/ {
      sub(/^.* mapping keys to the /, "", place)
      sub(/^response discriminator /, "response body ", place)
      sub(/ \[[a-z-]*\]\..*$/, "", place)
      had_kinds[operation " " place] = 1
    }
    /\[response-(property|body)-one-of-added\]/ {
      sub(/^[^`]*`[^`]*` to the /, "", place)
      sub(/ `oneOf` list/, "", place)
      sub(/ \[[a-z-]*\]\..*$/, "", place)
      line[++lines] = $0
      where[lines] = operation " " place
    }
    END { for (i = 1; i <= lines; i++) if (where[i] in had_kinds) print line[i] }
  '
}

status=0
compare changelog || status=$?
if [ "$status" -eq 0 ]; then
  known_kinds < "$work/report" | cat "$work/accepted" - > "$work/ignored"
  compare breaking --fail-on WARN --severity-levels levels --err-ignore ignored --warn-ignore ignored || status=$?
fi

case $status in
  0) echo "released-contract: $contract breaks nothing that release $tag has ($(grep -c . "$work/accepted" || true) accepted)." ;;
  1)
    cat "$work/report" >&2
    cat >&2 <<EOF
released-contract: the changes above to $contract break the apps or the servers of release $tag.
People update their server and their phones at different times, so both must keep working. Add instead of changing:
  - a new field of an answer is optional, and says what its absence means;
  - a new outcome of an operation is a 4xx with a code and a message, not a new 2xx;
  - a live message, or another shape with additionalProperties: false, gets no new field: add a new message or operation;
  - to replace something, add the new form and keep the old one.
"GET /live-message" stands for the live messages (WSMessage).
If there is no other way, ask the owner. Only the owner accepts a break: do not edit $accepted yourself.
EOF
    exit 1
    ;;
  *)
    cat "$work/report" >&2
    fail "oasdiff could not compare $contract with the one of release $tag (exit code $status)."
    ;;
esac
