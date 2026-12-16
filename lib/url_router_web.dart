import 'dart:async';

import 'package:web/web.dart' as web;

import 'url_router.dart';

/// Web build of the platform router: address-bar sync via package:web
/// (History.pushState / Location.pathname / window popstate stream).
/// Selected by the conditional import in `url_router.dart` only when
/// `dart.library.js_interop` is available — never compiled on the VM.
class WebArtifactUrlRouter implements ArtifactUrlRouter {
  StreamSubscription<web.PopStateEvent>? _popSub;

  @override
  String? md5InCurrentLocation() =>
      parseArtifactPath(web.window.location.pathname);

  @override
  String? fileNameInCurrentLocation() =>
      parseNameParam(web.window.location.search);

  @override
  void pushArtifact(final String md5) {
    web.window.history.pushState(null, '', artifactPath(md5));
  }

  @override
  void onPop(final void Function(String? md5) listener) {
    _popSub = web.window.onPopState.listen((final web.PopStateEvent _) {
      listener(parseArtifactPath(web.window.location.pathname));
    });
  }

  @override
  void dispose() {
    _popSub?.cancel();
    _popSub = null;
  }
}

ArtifactUrlRouter buildPlatformUrlRouter() => WebArtifactUrlRouter();
