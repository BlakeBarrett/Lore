# syntax=docker/dockerfile:1
#
# Lore server image: one container that serves the Flutter web build AND
# the /v1 API (owner decision 2026-12-12, WP-SERVER).
#
# BUILD CONTEXT IS THE REPO ROOT, and build/web must already exist on the
# host (built with the pinned Flutter 3.47.5 — same version CI uses):
#   flutter build web --release && docker build -f server/Dockerfile -t lore-server .
#
# Rationale: the web stage runs on the host/CI (which already builds web for
# the Firebase Hosting deploy), keeping this image small and the toolchain
# pin in one place (CI's flutter-version), instead of a 3 GB Flutter image.

# -------------------------------------------------------------- server build
# Debian-based dart image; the AOT exe below links against its glibc, so the
# runtime stage MUST keep the same Debian major (bookworm).
FROM dart:3.13.4 AS server-build

WORKDIR /src/server
COPY server/ ./
RUN dart pub get \
 && dart analyze --fatal-infos \
 && dart compile exe bin/server.dart -o /tmp/lore_server

# ------------------------------------------------------------------- runtime
FROM debian:bookworm-slim AS runtime

# TLS roots for Firestore REST + Google cert fetches.
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates \
 && rm -rf /var/lib/apt/lists/*

COPY --from=server-build /tmp/lore_server /usr/local/bin/lore_server
# Host/CI-built Flutter web bundle (run `flutter build web --release` first;
# the deploy-cloudrun workflow does this). Fails loudly if missing.
COPY build/web /static/web

# Cloud Run injects $PORT; 8080 is the local/docker default.
ENV PORT=8080 \
    STATIC_DIR=/static/web
EXPOSE 8080

WORKDIR /
CMD ["lore_server"]
