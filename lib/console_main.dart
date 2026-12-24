import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:lore/lore_console.dart';
import 'package:lore/repo/firestore_rest_repo.dart';
import 'package:lore/repo/server_rest_repo.dart';

/// Standalone Lore CLI (`bin/lore`, built by tool/build_console.dart with
/// `dart compile exe`).
///
/// This entry point — and everything it imports — must stay free of
/// `package:flutter`: the standalone Dart VM cannot embed it, and the
/// federated Firebase SDK plugins (auth/firestore) additionally ship no
/// Linux implementation.
///
/// Two backend bindings, selected by argument shape:
///
/// * Positional form `lore FILE|MD5 [--remark TEXT] [--name NAME]` →
///   [ServerRestLoreRepo], the public Lore server REST API. Anonymous
///   lookups need no configuration at all.
/// * Legacy commands (`get`, `add-remark`, `login`, `list-favorites`) →
///   [RestLoreRepo], direct Firestore/Identity-Toolkit REST.
///
/// Configuration (environment):
///   LORE_SERVER_URL    optional server origin for the positional file/MD5
///                      form (default https://loreapp.xyz). Non-HTTPS is
///                      refused except localhost/127.0.0.1/::1.
///   LORE_AGENT_TOKEN   optional agent bearer token for writes; wins over the
///                      `lore login` session. Tokens must never be passed via
///                      argv.
///   FIREBASE_PROJECT_ID required — the Firebase project id (legacy commands)
///   FIREBASE_WEB_API_KEY required for `lore login` only (Identity Toolkit)
///
/// Sign-in persists to ~/.config/lore/cli-session.json (0600).
Future<void> main(final List<String> args) async {
  // Both the positional file/MD5 form AND `delete-remark` talk to the
  // public server REST API with the same credential precedence — bind the
  // server backend for either, and do NOT demand FIREBASE_PROJECT_ID (that
  // config is for the legacy direct-Firestore commands only).
  final needsServerBackend = isLoreFileForm(args) ||
      (args.isNotEmpty && args.first.toLowerCase() == 'delete-remark');
  if (needsServerBackend) {
    final origin = serverOriginFromEnvironment();
    if (origin == null) {
      stderr.writeln('lore: LORE_SERVER_URL must be an origin '
          '(scheme://host[:port], no path) and HTTPS except for '
          'localhost/127.0.0.1/::1.');
      exit(2);
    }
    final backend = ServerRestLoreRepo(
      baseUrl: origin,
      credentialProvider: _resolveWriteCredential,
    );
    LoreConsole.fileBackend = backend;
    try {
      await LoreConsole(args).done;
    } finally {
      backend.close();
    }
    return;
  }
  final projectId = Platform.environment['FIREBASE_PROJECT_ID'] ?? '';
  final isHelp = args.isEmpty || args.first.toLowerCase() == 'help';
  if (projectId.isEmpty && !isHelp) {
    stderr.writeln('lore: FIREBASE_PROJECT_ID is not set.');
    stderr.writeln('    export FIREBASE_PROJECT_ID=<your-firebase-project-id>'
        '   (the projectId from lib/firebase_options.dart)');
    exit(2);
  }
  LoreConsole.api = RestLoreRepo(
    projectId: projectId,
    apiKey: Platform.environment['FIREBASE_WEB_API_KEY'],
  );
  await LoreConsole(args).done;
}

/// Write-credential precedence for the positional form. Lookups never read
/// credentials.
///
/// 1. `LORE_AGENT_TOKEN` (non-empty) wins,
/// 2. else the Firebase ID token from the `lore login` session
///    (`~/.config/lore/cli-session.json`), refreshed when expired,
/// 3. else `null` => a write attempt exits 2 without a network call.
Future<String?> _resolveWriteCredential() async {
  final agentToken = Platform.environment['LORE_AGENT_TOKEN'];
  if (agentToken != null && agentToken.isNotEmpty) {
    return agentToken;
  }
  final session = LoreCliSession.load(RestLoreRepo.defaultSessionPath());
  if (session == null) return null;
  if (session.idTokenExpired) {
    final client = http.Client();
    try {
      await session.refresh(
        httpClient: client,
        apiKey: session.apiKey ??
            Platform.environment['FIREBASE_WEB_API_KEY'] ??
            '',
      );
      session.persist();
    } on FirestoreRestException {
      // The endpoint answered (revoked/expired refresh token, missing
      // API key): the session credential is dead — treat as missing so
      // the console points at `lore login` (exit 2). A NETWORK failure
      // throws a raw client exception instead: let it propagate so the
      // console maps it to exit 5, never to a missing credential.
      return null;
    } finally {
      client.close();
    }
  }
  return session.idToken;
}
