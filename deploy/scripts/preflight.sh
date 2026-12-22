#!/bin/sh
# Checks the settings that compose cannot check, before anything else starts.
# Runs as a one-shot service on every `docker compose up`; PostgreSQL, the
# migration run and the app all wait for it to end with success. It prints
# every problem it finds, not only the first, and never prints a secret.
set -u
set -f # no file name expansion while the list of proxies is split

failed=0
problem() {
  echo "preflight: $*" >&2
  failed=1
}

# A password goes into a connection URL, so a character such as / + = @ : or #
# would change what the URL means. Only the characters that are safe in a URL
# are accepted; openssl rand -hex 32 gives such a value. A value that is too
# short is refused too: it is the guard against a placeholder left in .env.
check_password() {
  name=$1
  value=$(printenv "$name" || true)
  case "$value" in
    '') problem "$name is empty" ; return ;;
    *[!A-Za-z0-9._~-]*) problem "$name holds a character that is not URL-safe: use only letters, digits and . _ ~ - (make one with: openssl rand -hex 32)" ; return ;;
  esac
  if [ "${#value}" -lt 32 ]; then
    problem "$name is shorter than 32 characters (make one with: openssl rand -hex 32)"
  fi
}
check_password POSTGRES_PASSWORD
check_password POSTGRES_OWNER_PASSWORD
check_password POSTGRES_APP_PASSWORD

# Trusted proxies: the app believes X-Forwarded-For from these addresses, so a
# wide range lets anyone behind it choose the address the limits count.
# Refused: a prefix that covers more than a Docker network: IPv4 shorter than
# /16, IPv6 shorter than /48. Reading the address itself is left to the app,
# which refuses a list it cannot parse.
trusted=${HOMEGANIZR_HTTP_TRUSTED_PROXIES:-}
if [ -z "$trusted" ]; then
  problem "HOMEGANIZR_HTTP_TRUSTED_PROXIES is empty"
else
  old_ifs=$IFS
  IFS=,
  # shellcheck disable=SC2086 # splitting on commas is the point
  set -- $trusted
  IFS=$old_ifs
  for item in "$@"; do
    item=$(printf '%s' "$item" | tr -d ' ')
    case "$item" in
      */*)
        length=${item#*/}
        case "$length" in
          '' | *[!0-9]*) problem "HOMEGANIZR_HTTP_TRUSTED_PROXIES: '$item' has no valid prefix length"; continue ;;
        esac
        case "$item" in
          *:*) minimum=48 ;;
          *) minimum=16 ;;
        esac
        if [ "$length" -lt "$minimum" ]; then
          problem "HOMEGANIZR_HTTP_TRUSTED_PROXIES: '$item' covers far more than one Docker network. Use the subnet of the proxy network, or the proxy container's address"
        fi
        ;;
    esac
  done
fi

# The backup folder is bind-mounted from the host, so it already exists when
# this runs (compose refuses a missing one). The backup service runs as the
# postgres user of the image (uid 999); it must be able to write there.
if [ ! -w /backups ]; then
  problem "the backup folder is not writable by uid 999. On the host: sudo chown 999:999 \"\$HOMEGANIZR_BACKUP_DIR\" && sudo chmod 700 \"\$HOMEGANIZR_BACKUP_DIR\""
fi

if [ "$failed" -ne 0 ]; then
  echo "preflight: fix deploy/.env and run docker compose up -d again" >&2
  exit 1
fi
echo "preflight: ok"
