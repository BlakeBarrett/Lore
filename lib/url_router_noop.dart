import 'url_router.dart';

/// VM/non-web build of the platform router: inert. Selected by the
/// conditional import in `url_router.dart` when `dart.library.js_interop`
/// is unavailable (flutter test, desktop, mobile).
ArtifactUrlRouter buildPlatformUrlRouter() => const NullArtifactUrlRouter();
