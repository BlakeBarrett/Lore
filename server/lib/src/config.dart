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
/// * `MCP_ALLOWED_HOSTS` — comma-separated `Host` values accepted by the
///   `/mcp` endpoint's DNS-rebinding guard (default `loreapp.xyz`;
///   localhost/loopback are always allowed).
/// * `DEV_ALLOWED_UIDS` — comma-separated Firebase uids permitted to call
///   `/v1` and `/mcp` (the dev-environment whitelist). Unset ⇒ no gate
///   (prod behaviour).
class ServerConfig {
  ServerConfig({
    required this.port,
    this.firebaseProjectId,
    this.serviceAccountCredentialsPath,
    this.staticDir = 'static/web',
    this.mcpAllowedHosts = const <String>{'loreapp.xyz'},
    this.devAllowedUids,
  });

  factory ServerConfig.fromEnvironment(final Map<String, String> env) =>
      ServerConfig(
        port: int.tryParse(env['PORT'] ?? '') ?? 8080,
        firebaseProjectId: _nonEmpty(env['FIREBASE_PROJECT_ID']),
        serviceAccountCredentialsPath:
            _nonEmpty(env['GOOGLE_APPLICATION_CREDENTIALS']),
        staticDir: _nonEmpty(env['STATIC_DIR']) ?? 'static/web',
        mcpAllowedHosts: _hostList(env['MCP_ALLOWED_HOSTS']) ??
            const <String>{'loreapp.xyz'},
        devAllowedUids: _hostList(env['DEV_ALLOWED_UIDS']),
      );

  final int port;
  final String? firebaseProjectId;
  final String? serviceAccountCredentialsPath;
  final String staticDir;
  final Set<String> mcpAllowedHosts;
  final Set<String>? devAllowedUids;

  /// True when both project id and service-account creds are present:
  /// Firestore-backed API and Google-cert token verification.
  bool get hasFirestoreBackend =>
      firebaseProjectId != null && serviceAccountCredentialsPath != null;

  static String? _nonEmpty(final String? value) =>
      (value == null || value.trim().isEmpty) ? null : value.trim();

  static Set<String>? _hostList(final String? value) {
    final items = (value ?? '')
        .split(',')
        .map((final h) => h.trim())
        .where((final h) => h.isNotEmpty);
    return items.isEmpty ? null : items.toSet();
  }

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
