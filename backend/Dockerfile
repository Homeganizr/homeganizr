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
# An image without the web app is a broken image: fail the build, do not ship it.
RUN test -f internal/webui/dist/index.html
ARG VERSION=dev
ARG TARGETOS
ARG TARGETARCH
RUN CGO_ENABLED=0 GOOS=${TARGETOS} GOARCH=${TARGETARCH} \
    go build -trimpath -ldflags "-s -w -X main.version=${VERSION}" -o /out/homeganizr ./cmd/homeganizr

# Stage 3: the image that runs. No shell, no package manager, not root.
FROM gcr.io/distroless/static-debian13:nonroot
COPY --from=build /out/homeganizr /homeganizr
EXPOSE 8080
ENTRYPOINT ["/homeganizr"]
CMD ["serve"]
