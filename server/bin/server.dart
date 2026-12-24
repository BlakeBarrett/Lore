import 'dart:convert';
import 'dart:io';

import 'package:googleapis_auth/auth_io.dart'
    show
        AutoRefreshingAuthClient,
        clientViaMetadataServer,
        clientViaServiceAccount,
        ServiceAccountCredentials;
import 'package:logging/logging.dart';
import 'package:lore_server/lore_server.dart';

/// Cloud Run entrypoint. Config comes from the environment (README covers
/// every variable). With `GOOGLE_APPLICATION_CREDENTIALS` +
/// `FIREBASE_PROJECT_ID` the API is Firestore-backed via a service-account
/// key file; with only `FIREBASE_PROJECT_ID` on Cloud Run (`K_SERVICE` set)
/// it is Firestore-backed via the metadata server using the container's own
/// service account — and boot fails loudly if those credentials can't be
/// obtained (a silently in-memory API 404s everything in production).
/// With neither, the server boots in dev mode (in-memory API, mutations
/// answer 503).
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

  final onCloudRun = Platform.environment.containsKey('K_SERVICE');
  final LoreApi api;
  final AgentStore agentStore;
  final TokenVerifier verifier;
  if (config.hasFirestoreBackend ||
      (config.firebaseProjectId != null && onCloudRun)) {
    // Firestore-backed. Credentials: explicit service-account key file when
    // configured, else the metadata server (Cloud Run attaches the
    // container's service account there — full-scope token, auto-refreshed).
    final authClient = config.serviceAccountCredentialsPath == null
        ? await _metadataClientOrDie(log)
        : await clientViaServiceAccount(
            ServiceAccountCredentials.fromJson(
                File(config.serviceAccountCredentialsPath!).readAsStringSync()),
            <String>[FirestoreLoreApi.datastoreScope]);
    api = FirestoreLoreApi(
        projectId: config.firebaseProjectId!, client: authClient);
    agentStore = FirestoreAgentStore(
        projectId: config.firebaseProjectId!, client: authClient);
    verifier = FirebaseIdTokenVerifier(
      projectId: config.firebaseProjectId!,
      keySource: GoogleCertificateKeySource(
        endpoint: Uri.parse(Platform.environment['FIREBASE_SIGNING_KEYS_URL'] ??
            GoogleCertificateKeySource.firebaseIdTokenCertificates.toString()),
      ),
    );
    log.info('Firestore-backed API for project '
        '"${config.firebaseProjectId}" '
        '(${config.serviceAccountCredentialsPath == null ? "metadata-server ADC" : "service-account key"}).');
  } else {
    api = InMemoryLoreApi();
    agentStore = InMemoryAgentStore();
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
      api: api,
      tokenVerifier: verifier,
      staticDir: config.staticDir,
      mcpAllowedHosts: config.mcpAllowedHosts,
      allowedUids: config.devAllowedUids,
      agentStore: agentStore);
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

/// Metadata-server ADC for the container's own service account. On Cloud Run
/// this must succeed — refusing to serve in-memory data beats booting a
/// server that 404s every read.
Future<AutoRefreshingAuthClient> _metadataClientOrDie(final Logger log) async {
  try {
    return await clientViaMetadataServer();
  } on Exception catch (e) {
    log.severe('FIREBASE_PROJECT_ID is set on Cloud Run but the metadata '
        'server did not yield credentials for the container service account '
        '— refusing to start with an in-memory API. Error: $e');
    exit(70); // EX_SOFTWARE
  }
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
