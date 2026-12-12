import 'dart:convert';
import 'dart:io';

import 'package:googleapis_auth/auth_io.dart'
    show clientViaServiceAccount, ServiceAccountCredentials;
import 'package:logging/logging.dart';
import 'package:lore_server/lore_server.dart';

/// Cloud Run entrypoint. Config comes from the environment (README covers
/// every variable). With `GOOGLE_APPLICATION_CREDENTIALS` +
/// `FIREBASE_PROJECT_ID` the API is Firestore-backed and ID tokens are
/// verified against Google's certificates; without them the server boots
/// in dev mode (in-memory API, mutations answer 503).
Future<void> main(final List<String> args) async {
  _setupLogging();
  final log = Logger('lore_server.boot');

  final config = ServerConfig.fromEnvironment(Platform.environment);
  try {
    config.validate();
  } on StateError catch (e) {
    log.severe(e.message);
    exit(64); // EX_USAGE
  }

  final LoreApi api;
  final TokenVerifier verifier;
  if (config.hasFirestoreBackend) {
    final credentials = ServiceAccountCredentials.fromJson(
        File(config.serviceAccountCredentialsPath!).readAsStringSync());
    final authClient = await clientViaServiceAccount(
        credentials, <String>[FirestoreLoreApi.datastoreScope]);
    api = FirestoreLoreApi(
        projectId: config.firebaseProjectId!, client: authClient);
    verifier = FirebaseIdTokenVerifier(
      projectId: config.firebaseProjectId!,
      keySource: GoogleCertificateKeySource(
        endpoint: Uri.parse(Platform.environment['FIREBASE_SIGNING_KEYS_URL'] ??
            GoogleCertificateKeySource.firebaseIdTokenCertificates.toString()),
      ),
    );
    log.info('Firestore-backed API for project '
        '"${config.firebaseProjectId}" (service-account ADC).');
  } else {
    api = InMemoryLoreApi();
    verifier = config.firebaseProjectId == null
        ? const UnconfiguredTokenVerifier()
        : FirebaseIdTokenVerifier(
            projectId: config.firebaseProjectId!,
            keySource: GoogleCertificateKeySource(
              endpoint: Uri.parse(
                  Platform.environment['FIREBASE_SIGNING_KEYS_URL'] ??
                      GoogleCertificateKeySource.firebaseIdTokenCertificates
                          .toString()),
            ),
          );
    log.warning('No GOOGLE_APPLICATION_CREDENTIALS — using InMemoryLoreApi. '
        'Data does not persist and mutations are '
        '${config.firebaseProjectId == null ? "disabled" : "auth-gated"}.');
  }

  final handler = buildLoreServer(
      api: api, tokenVerifier: verifier, staticDir: config.staticDir);
  final server = await serveLoreServer(handler: handler, port: config.port);
  log.info('lore_server listening on :${server.port} '
      '(static dir: ${config.staticDir})');

  // Cloud Run sends SIGTERM for revision shutdown; exit promptly.
  ProcessSignal.sigterm.watch().listen((final _) async {
    log.info('SIGTERM — shutting down.');
    await server.close(force: true);
    exit(0);
  });
  ProcessSignal.sigint.watch().listen((final _) async {
    log.info('SIGINT — shutting down.');
    await server.close(force: true);
    exit(0);
  });
}

void _setupLogging() {
  Logger.root.level = Level.INFO;
  Logger.root.onRecord.listen((final record) {
    // One line per record; Cloud Logging parses `severity`.
    stdout.writeln(jsonEncode(<String, Object?>{
      'severity': record.level.name,
      'time': record.time.toUtc().toIso8601String(),
      'logger': record.loggerName,
      'message': record.message,
      if (record.error != null) 'error': '${record.error}',
      if (record.stackTrace != null) 'stack': '${record.stackTrace}',
    }));
  });
}
