import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// What the server told us about THIS deployment's access policy.
///
/// Dev deployments set `DEV_ALLOWED_UIDS` and answer `GET /v1/gate` with
/// `{"locked": true, "allowlistUids": [...]}`; every other deployment
/// (prod) answers `{"locked": false, "allowlistUids": []}` and the lock
/// screen below can never render (owner decision 2026-12-13: the lock page
/// is a dev-only affordance, prod must never show it). The server-side uid
/// gate on /v1 + /mcp remains the enforcement; this is the friendly front
/// door so strangers meet a sign-in screen instead of a wall of 401s.
class DeploymentGate {
  const DeploymentGate({required this.locked, required this.allowlistUids});

  final bool locked;
  final Set<String> allowlistUids;

  /// True when [user] may use this deployment. On a locked deployment only
  /// a signed-in, NON-anonymous user whose uid is allowlisted passes — the
  /// silent anonymous sign-in every guest gets (AppConfig.ensureSignedIn)
  /// must not read as "signed in" here. On an unlocked deployment everyone
  /// passes, including signed-out visitors.
  bool permits(final User? user) {
    if (!locked) return true;
    if (user == null || user.isAnonymous) return false;
    return allowlistUids.contains(user.uid);
  }

  /// Fetches the deployment's gate policy from its own origin.
  ///
  /// Returns null — meaning "unknown, behave as unlocked" — whenever the
  /// policy cannot be established: non-web platforms (the gate is a
  /// property of the web deployment's origin), a non-200 answer, an
  /// unparseable body, or any network failure. Fail-open is deliberate:
  /// the server-side uid gate is the actual enforcement, and a flaky
  /// gate probe must not brick the app shell.
  static Future<DeploymentGate?> fetch({
    final http.Client? client,
    final bool? isWeb,
  }) async {
    final web = isWeb ?? kIsWeb;
    if (!web) return null;
    final owned = client == null;
    final http.Client c = client ?? http.Client();
    try {
      final response = await c
          .get(Uri.base.resolve('/v1/gate'))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return null;
      return tryParse(jsonDecode(response.body));
    } catch (e) {
      debugPrint('Deployment gate probe failed; behaving as unlocked: $e');
      return null;
    } finally {
      if (owned) c.close();
    }
  }

  /// Parses a decoded /v1/gate body. Anything that is not the expected
  /// shape yields null (fail-open), never a throw.
  static DeploymentGate? tryParse(final Object? body) {
    if (body is! Map<String, dynamic>) return null;
    final locked = body['locked'] == true;
    final uids = body['allowlistUids'];
    final allowlist =
        uids is List ? uids.whereType<String>().toSet() : <String>{};
    // A locked gate with no allowlist would lock everyone out — treat that
    // malformed answer as unknown rather than bricking the UI.
    if (locked && allowlist.isEmpty) return null;
    return DeploymentGate(locked: locked, allowlistUids: allowlist);
  }
}
