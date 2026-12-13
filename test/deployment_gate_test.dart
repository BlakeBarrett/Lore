import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lore/deployment_gate.dart';

/// Unit tests for the deployment gate policy (the /v1/gate answer that
/// drives the dev-only lock screen): parsing, fail-open behavior, and the
/// [DeploymentGate.permits] rule. No Firebase, no sockets — [fetch] takes
/// an injected client and an explicit `isWeb` flag.
class _FakeUser implements User {
  _FakeUser({required this.uid, this.isAnonymous = false});

  @override
  final String uid;

  @override
  final bool isAnonymous;

  @override
  dynamic noSuchMethod(final Invocation invocation) =>
      throw UnimplementedError('_FakeUser: $invocation not stubbed');
}

void main() {
  group('tryParse', () {
    test('locked answer keeps the allowlist', () {
      final gate = DeploymentGate.tryParse(
          jsonDecode('{"locked": true, "allowlistUids": ["alice", "bob"]}'));
      expect(gate, isNotNull);
      expect(gate!.locked, isTrue);
      expect(gate.allowlistUids, <String>{'alice', 'bob'});
    });

    test('unlocked answer with empty allowlist is usable', () {
      final gate = DeploymentGate.tryParse(jsonDecode('{"locked": false}'));
      expect(gate, isNotNull);
      expect(gate!.locked, isFalse);
      expect(gate.allowlistUids, isEmpty);
    });

    test('locked with no allowlist is treated as unknown (fail-open)', () {
      // A locked gate with an empty allowlist would lock everyone out —
      // that answer is malformed, never a policy.
      expect(
          DeploymentGate.tryParse(
              jsonDecode('{"locked": true, "allowlistUids": []}')),
          isNull);
    });

    test('non-string entries in the allowlist are dropped', () {
      final gate = DeploymentGate.tryParse(
          jsonDecode('{"locked": true, "allowlistUids": ["alice", 7]}'));
      expect(gate!.allowlistUids, <String>{'alice'});
    });

    test('garbage bodies yield null, never a throw', () {
      expect(DeploymentGate.tryParse(null), isNull);
      expect(DeploymentGate.tryParse('nope'), isNull);
      expect(DeploymentGate.tryParse(<dynamic>[]), isNull);
    });

    test('a body without a locked key reads as unlocked (fail-open)', () {
      final gate = DeploymentGate.tryParse(<String, dynamic>{});
      expect(gate, isNotNull);
      expect(gate!.locked, isFalse);
    });
  });

  group('permits', () {
    const locked =
        DeploymentGate(locked: true, allowlistUids: <String>{'alice'});
    const unlocked = DeploymentGate(locked: false, allowlistUids: <String>{});

    test('unlocked deployments permit everyone', () {
      expect(unlocked.permits(null), isTrue);
      expect(unlocked.permits(_FakeUser(uid: 'anyone')), isTrue);
    });

    test('locked: allowlisted non-anonymous user passes', () {
      expect(locked.permits(_FakeUser(uid: 'alice')), isTrue);
    });

    test('locked: strangers, anon guests and other uids are stopped', () {
      expect(locked.permits(null), isFalse);
      // The silent anonymous session every guest gets must NOT read as
      // "signed in" on a locked deployment.
      expect(
          locked.permits(_FakeUser(uid: 'anon-1', isAnonymous: true)), isFalse);
      expect(locked.permits(_FakeUser(uid: 'bob')), isFalse);
    });
  });

  group('fetch', () {
    test('non-web platforms skip the probe entirely', () async {
      var called = false;
      final client = MockClient((final request) async {
        called = true;
        return http.Response('{}', 200);
      });
      final gate = await DeploymentGate.fetch(client: client, isWeb: false);
      expect(gate, isNull);
      expect(called, isFalse);
    });

    test('web: a 200 JSON answer becomes the policy', () async {
      final client = MockClient((final request) async => http.Response(
          jsonEncode({
            'locked': true,
            'allowlistUids': ['alice']
          }),
          200));
      final gate = await DeploymentGate.fetch(client: client, isWeb: true);
      expect(gate, isNotNull);
      expect(gate!.locked, isTrue);
      expect(gate.allowlistUids, <String>{'alice'});
    });

    test('web: non-200, bad JSON and network errors all fail open', () async {
      expect(
          await DeploymentGate.fetch(
              client: MockClient((final r) async => http.Response('no', 500)),
              isWeb: true),
          isNull);
      expect(
          await DeploymentGate.fetch(
              client:
                  MockClient((final r) async => http.Response('<html>', 200)),
              isWeb: true),
          isNull);
      expect(
          await DeploymentGate.fetch(
              client: MockClient(
                  (final r) async => throw http.ClientException('offline')),
              isWeb: true),
          isNull);
    });
  });
}
