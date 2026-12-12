import 'dart:io';

/// Environment-driven server configuration (see server/README.md).
///
/// * `PORT` — listen port (Cloud Run injects this; default 8080).
/// * `FIREBASE_PROJECT_ID` — Firebase project; the OIDC audience for ID
///   tokens and the Firestore database to read. Without it the API runs
///   with [InMemoryLoreApi] and mutations answer 503.
/// * `GOOGLE_APPLICATION_CREDENTIALS` — service-account JSON path; when set
///   (together with `FIREBASE_PROJECT_ID`) the API is
///   `FirestoreLoreApi` instead of `InMemoryLoreApi`.
/// * `STATIC_DIR` — web build to serve at `/` (default `static/web`,
///   which is where the Dockerfile puts `flutter build web` output).
/// * `FIREBASE_SIGNING_KEYS_URL` — optional override of the certificate
///   endpoint used to verify ID tokens.
class ServerConfig {
  ServerConfig({
    required this.port,
    this.firebaseProjectId,
    this.serviceAccountCredentialsPath,
    this.staticDir = 'static/web',
  });

  factory ServerConfig.fromEnvironment(final Map<String, String> env) =>
      ServerConfig(
        port: int.tryParse(env['PORT'] ?? '') ?? 8080,
        firebaseProjectId: _nonEmpty(env['FIREBASE_PROJECT_ID']),
        serviceAccountCredentialsPath:
            _nonEmpty(env['GOOGLE_APPLICATION_CREDENTIALS']),
        staticDir: _nonEmpty(env['STATIC_DIR']) ?? 'static/web',
      );

  final int port;
  final String? firebaseProjectId;
  final String? serviceAccountCredentialsPath;
  final String staticDir;

  /// True when both project id and service-account creds are present:
  /// Firestore-backed API and Google-cert token verification.
  bool get hasFirestoreBackend =>
      firebaseProjectId != null && serviceAccountCredentialsPath != null;

  static String? _nonEmpty(final String? value) =>
      (value == null || value.trim().isEmpty) ? null : value.trim();

  /// Boot-time validation: throws [StateError] with an actionable message.
  void validate() {
    if (serviceAccountCredentialsPath != null && firebaseProjectId == null) {
      throw StateError(
          'GOOGLE_APPLICATION_CREDENTIALS is set but FIREBASE_PROJECT_ID is '
          'missing — refusing to start with a half-configured Firestore '
          'backend.');
    }
    final path = serviceAccountCredentialsPath;
    if (path != null && !File(path).existsSync()) {
      throw StateError('GOOGLE_APPLICATION_CREDENTIALS points at $path, '
          'which does not exist.');
    }
  }
}
