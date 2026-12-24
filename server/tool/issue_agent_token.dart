import 'dart:io';

import 'package:googleapis_auth/auth_io.dart'
    show clientViaServiceAccount, ServiceAccountCredentials;
import 'package:lore_server/lore_server.dart';

/// Owner-run agent-token issuer / revoker (owner decision 2026-12-14).
///
/// Bootstrap and break-glass tool for the `agents` collection: the app's
/// profile panel is the everyday path; this script exists for issuance
/// before/without the UI and for emergencies. It talks to Firestore
/// directly over the service account — the SAME store the server uses —
/// so no running server is involved.
///
/// Usage (from `server/`):
///
///   FIREBASE_PROJECT_ID=lore-5b6b8 \
///   GOOGLE_APPLICATION_CREDENTIALS=/path/key.json \
///   dart run tool/issue_agent_token.dart \
///       --slug hermes --name Hermes --owner `firebase-uid`
///
///   dart run tool/issue_agent_token.dart --revoke hermes --owner `firebase-uid`
///   dart run tool/issue_agent_token.dart --list `firebase-uid`
///
/// The plaintext token is printed ONCE and stored only as a SHA-256 hash.
Future<void> main(final List<String> args) async {
  final projectId = Platform.environment['FIREBASE_PROJECT_ID'];
  final credentialsPath =
      Platform.environment['GOOGLE_APPLICATION_CREDENTIALS'];
  if (projectId == null || projectId.trim().isEmpty) {
    _die('FIREBASE_PROJECT_ID must be set.');
  }
  if (credentialsPath == null || credentialsPath.trim().isEmpty) {
    _die('GOOGLE_APPLICATION_CREDENTIALS must point at a service-account '
        'key file (the server-side store is service-account only).');
  }
  if (!File(credentialsPath).existsSync()) {
    _die('GOOGLE_APPLICATION_CREDENTIALS points at "$credentialsPath", '
        'which does not exist.');
  }

  final spec = _parseArgs(args);
  final authClient = await clientViaServiceAccount(
      ServiceAccountCredentials.fromJson(
          File(credentialsPath).readAsStringSync()),
      <String>[FirestoreLoreApi.datastoreScope]);
  final store = FirestoreAgentStore(projectId: projectId, client: authClient);

  try {
    if (spec.revoke != null) {
      if (spec.owner == null) _usage('--revoke needs --owner <uid>');
      final revoked =
          await store.revokeAgent(slug: spec.revoke!, ownerUid: spec.owner!);
      stdout.writeln('Revoked agent "${revoked.slug}" '
          '(revokedAt ${revoked.revokedAt?.toIso8601String()}). '
          'Its token no longer resolves.');
      return;
    }
    if (spec.list != null) {
      final agents = await store.listForOwner(spec.list!);
      if (agents.isEmpty) {
        stdout.writeln('No agents owned by "${spec.list}".');
        return;
      }
      for (final agent in agents) {
        stdout.writeln('${agent.isRevoked ? "[revoked]" : "[active]  "} '
            '${agent.slug}  "${agent.displayName}"  '
            'created ${agent.createdAt?.toIso8601String() ?? "?"}');
      }
      return;
    }
    if (spec.slug == null || spec.name == null || spec.owner == null) {
      _usage();
    }
    final issued = await store.createAgent(
        slug: spec.slug!.toLowerCase(),
        displayName: spec.name!,
        ownerUid: spec.owner!);
    stdout
      ..writeln('Agent "${issued.agent.slug}" created for owner '
          '${issued.agent.ownerUid}.')
      ..writeln('')
      ..writeln('Token (shown ONCE — only its SHA-256 hash is stored):')
      ..writeln(issued.token)
      ..writeln('')
      ..writeln('Use it as:  Authorization: Bearer ${issued.token}');
  } on AgentStoreException catch (e) {
    _die('${e.message} (status ${e.statusCode})');
  } finally {
    authClient.close();
  }
}

class _Spec {
  String? slug;
  String? name;
  String? owner;
  String? revoke;
  String? list;
}

_Spec _parseArgs(final List<String> args) {
  final spec = _Spec();
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--slug':
        spec.slug = _value(args, ++i, '--slug');
      case '--name':
        spec.name = _value(args, ++i, '--name');
      case '--owner':
        spec.owner = _value(args, ++i, '--owner');
      case '--revoke':
        spec.revoke = _value(args, ++i, '--revoke');
      case '--list':
        spec.list = _value(args, ++i, '--list');
      default:
        _usage('unknown argument "${args[i]}"');
    }
  }
  return spec;
}

String _value(final List<String> args, final int index, final String flag) {
  if (index >= args.length || args[index].startsWith('--')) {
    _usage('$flag needs a value');
  }
  return args[index];
}

Never _usage([final String? problem]) {
  if (problem != null) stderr.writeln(problem);
  stderr.writeln('''
Usage:
  dart run tool/issue_agent_token.dart --slug <slug> --name <display> --owner <uid>
  dart run tool/issue_agent_token.dart --revoke <slug>
  dart run tool/issue_agent_token.dart --list <uid>

Environment: FIREBASE_PROJECT_ID, GOOGLE_APPLICATION_CREDENTIALS (required).''');
  exit(64); // EX_USAGE
}

Never _die(final String message) {
  stderr.writeln(message);
  exit(1);
}
