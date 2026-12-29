#!/bin/sh
# Makes the web release in app/build/web: what the server embeds. Used by mise (build:web) and by backend/Dockerfile.
#
#   tool/release.sh <version>     the version that the server reports too, such as v1.2.0
set -eu

version=${1:-}
case $version in
  '' | *[!A-Za-z0-9._+-]*)
    echo "usage: release.sh <version>, with only letters, digits and . _ + -" >&2
    exit 1
    ;;
esac

cd "$(dirname "$0")/.."
# Start clean: a file that an earlier build left would be served too.
rm -rf build/web
flutter pub get --enforce-lockfile
flutter build web --no-pub --release --no-web-resources-cdn "--dart-define=HOMEGANIZR_VERSION=$version"

# What the app never asks for. The service worker must not ship: it could keep an old build alive after an upgrade.
cd build/web
rm -rf flutter_service_worker.js .last_build_id canvaskit/skwasm* canvaskit/wimp* canvaskit/webparagraph
find . \( -name '*.map' -o -path './canvaskit/*' -name '*.symbols' \) -type f -exec rm -f {} +
# The package of the phone's notifications brings a service worker of its own.
rm -rf assets/packages/flutter_local_notifications_web
