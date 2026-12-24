# One image for the whole app: the Go server with the Flutter app built into it.
# Build context is the repository root:
#   docker build -f backend/Dockerfile --build-arg VERSION=<version> .
# The tool versions are the ones in mise.toml (flutter, go). A test in
# .github/scripts compares them.

# Stage 1: the web release of the Flutter app. Its output does not depend on the
# platform, so it is built once, on the builder's own platform. Nothing of this
# stage reaches the image but that output.
#
# Flutter has no Linux archive for arm64. Its repository works on both: the
# commit is fixed here, and the tag of the version must still point at it. The
# commit names the engine and the Dart SDK that Flutter then downloads. To change
# the version, change both lines:
#   git ls-remote https://github.com/flutter/flutter refs/tags/<version>
FROM --platform=$BUILDPLATFORM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS web
ENV FLUTTER_VERSION=3.50.4
ENV FLUTTER_COMMIT=fd84ba6db81a704a5cc59ea539c3ecc244c930b3
ENV FLUTTER_SUPPRESS_ANALYTICS=true DASH__SUPPRESS_ANALYTICS=true PATH=/opt/flutter/bin:$PATH
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl git unzip \
    && rm -rf /var/lib/apt/lists/*
RUN set -eu; \
    git init --quiet /opt/flutter; \
    cd /opt/flutter; \
    git remote add origin https://github.com/flutter/flutter.git; \
    git fetch --quiet --depth 1 origin "refs/tags/${FLUTTER_VERSION}:refs/tags/${FLUTTER_VERSION}"; \
    if [ "$(git rev-parse "refs/tags/${FLUTTER_VERSION}^{commit}")" != "${FLUTTER_COMMIT}" ]; then \
      echo "The Flutter tag ${FLUTTER_VERSION} is not the commit ${FLUTTER_COMMIT}" >&2; exit 1; \
    fi; \
    git -c advice.detachedHead=false checkout --quiet "${FLUTTER_COMMIT}"; \
    flutter precache --web --no-android --no-ios --no-linux --no-macos --no-windows --no-fuchsia; \
    flutter --version | grep -F "Flutter ${FLUTTER_VERSION} "
WORKDIR /src/app
# The packages change less often than the source: a layer of their own.
COPY app/pubspec.yaml app/pubspec.lock ./
RUN flutter pub get --enforce-lockfile
COPY app/ ./
# The app compares its version with the server's, to say that a new one is out.
# release.sh refuses a version that is not a plain one.
ARG VERSION=dev
RUN tool/release.sh "${VERSION}"

# Stage 2: the server, with the built web files embedded (internal/webui).
FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine AS build
WORKDIR /src
COPY backend/go.mod backend/go.sum ./
RUN go mod download
COPY backend/ ./
COPY --from=web /src/app/build/web ./internal/webui/dist
ARG VERSION=dev
# The version goes into -ldflags, which Go splits at spaces: refuse anything that
# is not a plain version (a tag, or the output of git describe).
RUN case "${VERSION}" in ''|*[!A-Za-z0-9._+-]*) echo "VERSION must use only letters, digits and . _ + -" >&2; exit 1;; esac
# An image without the web app is a broken image. This one test, on the
# builder's own platform, proves that the embed holds the real page, its scripts
# with this version and its renderer, and fails the build if one is missing.
RUN CGO_ENABLED=0 HOMEGANIZR_REQUIRE_WEB=1 HOMEGANIZR_VERSION="${VERSION}" go test ./internal/webui -run '^TestEmbeddedFiles$'
ARG TARGETOS
ARG TARGETARCH
RUN CGO_ENABLED=0 GOOS=${TARGETOS} GOARCH=${TARGETARCH} \
    go build -trimpath -ldflags "-s -w -X main.version=${VERSION}" -o /out/homeganizr ./cmd/homeganizr
# The folder of the pictures. An empty volume mounted on it takes its owner and
# mode: the app's user writes, and so does its group (the restore is in it).
RUN mkdir -p /out/data/pictures && chmod 0770 /out/data/pictures

# Stage 3: the image that runs. No shell, no package manager, not root.
FROM gcr.io/distroless/static-debian13:nonroot
COPY --from=build /out/homeganizr /homeganizr
COPY --from=build --chown=65532:65532 /out/data /data
ENV HOMEGANIZR_PICTURES_DIR=/data/pictures
EXPOSE 8080
ENTRYPOINT ["/homeganizr"]
CMD ["serve"]
