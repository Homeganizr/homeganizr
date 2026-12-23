# One image for the whole app: the Go server with the web app built into it.
# Build context is the repository root:
#   docker build -f backend/Dockerfile --build-arg VERSION=<version> .
# The tool versions are the ones in mise.toml (node, go).

# Stage 1: the web app. Its output does not depend on the platform, so it is
# built once, on the builder's own platform.
FROM --platform=$BUILDPLATFORM node:26.15.0-alpine AS web
WORKDIR /src/web
COPY web/package.json web/package-lock.json ./
RUN npm ci
COPY web/ ./
# vite.config.ts reads the version from HOMEGANIZR_VERSION: there is no git in
# the build, and the web app would otherwise report "dev".
ARG VERSION=dev
ENV HOMEGANIZR_VERSION=${VERSION}
RUN npm run build:bundle

# Stage 2: the server, with the built web files embedded (internal/webui).
FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine AS build
WORKDIR /src
COPY backend/go.mod backend/go.sum ./
RUN go mod download
COPY backend/ ./
COPY --from=web /src/web/dist ./internal/webui/dist
# An image without the web app is a broken image. This one test, on the
# builder's own platform, proves that the embed holds the real page and a real
# script, and fails the build if the web files were not copied in.
RUN CGO_ENABLED=0 HOMEGANIZR_REQUIRE_WEB=1 go test ./internal/webui -run '^TestEmbeddedFiles$'
ARG VERSION=dev
ARG TARGETOS
ARG TARGETARCH
# The version goes into -ldflags, which Go splits at spaces: refuse anything that
# is not a plain version (a tag, or the output of git describe).
RUN case "${VERSION}" in ''|*[!A-Za-z0-9._+-]*) echo "VERSION must use only letters, digits and . _ + -" >&2; exit 1;; esac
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
