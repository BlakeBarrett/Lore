import 'url_router_noop.dart' if (dart.library.js_interop) 'url_router_web.dart'
    as impl;

/// Deep-link routing for the selected artifact (owner report 2026-12-13:
/// selecting a favorite left the address bar at `/`, so every refresh
/// dropped the selection).
///
/// On web, [platformUrlRouter] keeps the address bar in sync with the
/// controller's selection via `history.pushState` (no reload; the browser
/// back button walks artifact history), restores the named artifact on
/// startup, and re-syncs on back/forward. Non-web platforms get the no-op
/// router — desktop has no address bar — and widget tests inject a fake.
///
/// The address is the bare hash at the root: `/<md5>` (owner decision
/// 2026-12-13, suppressing the earlier `/artifact/<md5>` segment). The
/// SERVER 301s the legacy shape to the new one (server/lib/src/http/app.dart)
/// and serves index.html for root hash paths, so deep links survive a hard
/// refresh without further server work.
///
/// This file is VM-safe by design: the `package:web` glue lives behind the
/// conditional import above, so flutter test (VM) compiles the stub.

/// Matches a root-level `/32-hex-md5` (optional trailing slash),
/// case-insensitive hex. The legacy `/artifact/<md5>` shape is NOT
/// accepted here — the server redirects it before the client sees it.
final RegExp _artifactPath = RegExp(r'^/([a-fA-F0-9]{32})/?$');

/// Parses an artifact deep-link [path] into its md5 (lowercased), or null
/// when the path is not an artifact link. Pure — unit-testable off-web.
String? parseArtifactPath(final String path) {
  final RegExpMatch? match = _artifactPath.firstMatch(path);
  return match?.group(1)?.toLowerCase();
}

/// The address-bar path that identifies [md5].
String artifactPath(final String md5) => '/$md5';

/// Seam for the browser-URL operations the scaffold needs.
abstract class ArtifactUrlRouter {
  /// The md5 named by the current location, or null.
  String? md5InCurrentLocation();

  /// Points the address bar at the artifact WITHOUT reloading the page.
  void pushArtifact(final String md5);

  /// Calls [listener] when the user navigates back/forward; the argument is
  /// the md5 in the NEW location (null for non-artifact paths).
  void onPop(final void Function(String? md5) listener);

  void dispose();
}

/// No-op router: non-web platforms (and any build that should not route).
class NullArtifactUrlRouter implements ArtifactUrlRouter {
  const NullArtifactUrlRouter();

  @override
  String? md5InCurrentLocation() => null;

  @override
  void pushArtifact(final String md5) {}

  @override
  void onPop(final void Function(String? md5) listener) {}

  @override
  void dispose() {}
}

/// Platform router factory: the web history-sync router on web, the no-op
/// router everywhere else. (Conditional import — see file header.)
ArtifactUrlRouter platformUrlRouter() => impl.buildPlatformUrlRouter();
