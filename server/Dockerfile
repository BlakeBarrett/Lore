# syntax=docker/dockerfile:1
#
# Lore server image: one container that serves the Flutter web build AND
# the /v1 API (owner decision 2026-12-12, WP-SERVER).
#
# BUILD CONTEXT IS THE REPO ROOT (the web stage needs the Flutter app):
#   docker build -f server/Dockerfile -t lore-server .
#
# NOTE: not built in CI yet — Cloud Run / Artifact Registry are not enabled
# on lore-5b6b8; first build is part of the console work in the launch plan.

# ---------------------------------------------------------------- web build
# Pinned Flutter (matches the app's dev SDK 3.47.5). The pubspec-only layer
# keeps `flutter pub get` cached until dependencies actually change.
FROM ghcr.io/cirruslabs/flutter:3.47.5 AS web-build

WORKDIR /src
COPY pubspec.yaml pubspec.lock ./
RUN --mount=type=cache,target=/root/.pub-cache flutter pub get

# Only the paths `flutter build web` reads — not android/ios/macos/etc.
COPY web/ ./web/
COPY lib/ ./lib/
COPY assets/ ./assets/
COPY l10n.yaml ./
RUN flutter build web --release

# -------------------------------------------------------------- server build
# Debian-based dart image; the AOT exe below links against its glibc, so the
# runtime stage MUST keep the same Debian major (bookworm).
FROM dart:3.13.4 AS server-build

WORKDIR /src/server
COPY server/pubspec.yaml server/pubspec.lock ./
RUN --mount=type=cache,target=/root/.pub-cache dart pub get

COPY server/ ./
RUN dart pub get --offline \
 && dart analyze --fatal-infos \
 && dart compile exe bin/server.dart -o /tmp/lore_server

# ------------------------------------------------------------------- runtime
FROM debian:bookworm-slim AS runtime

# TLS roots for Firestore REST + Google cert fetches.
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates \
 && rm -rf /var/lib/apt/lists/*

COPY --from=server-build /tmp/lore_server /usr/local/bin/lore_server
COPY --from=web-build /src/build/web /static/web

# Cloud Run injects $PORT; 8080 is the local/docker default.
ENV PORT=8080 \
    STATIC_DIR=/static/web
EXPOSE 8080

WORKDIR /
CMD ["lore_server"]
