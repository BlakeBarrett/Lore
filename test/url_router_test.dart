import 'package:lore/app_config.dart';
import 'package:lore/artifact.dart';
import 'package:lore/lore_app.dart';
import 'package:lore/lore_controller.dart';
import 'package:lore/l10n/app_localizations.dart';
import 'package:lore/url_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils.dart';

/// Scriptable router for the scaffold wiring tests: records pushes, serves
/// a scripted startup location, and fires synthetic pop events.
class FakeArtifactUrlRouter implements ArtifactUrlRouter {
  FakeArtifactUrlRouter({this.initialMd5});

  final String? initialMd5;
  final List<String> pushed = <String>[];
  void Function(String? md5)? _listener;

  @override
  String? md5InCurrentLocation() => initialMd5;

  @override
  void pushArtifact(final String md5) => pushed.add(md5);

  @override
  void onPop(final void Function(String? md5) listener) => _listener = listener;

  @override
  void dispose() => _listener = null;

  void simulatePop(final String? md5) => _listener?.call(md5);
}

/// Pure tests for the artifact deep-link path parsing (the web glue in
/// [WebArtifactUrlRouter] is thin by design — everything that can be
/// tested off-browser is), plus the scaffold wiring that drives it.
void main() {
  const String md5 = '3e25960a79dbc69b674cd4ec67a72c62';

  group('parseArtifactPath', () {
    test('a valid artifact path yields the md5', () {
      expect(parseArtifactPath('/artifact/$md5'), md5);
    });

    test('a trailing slash is tolerated', () {
      expect(parseArtifactPath('/artifact/$md5/'), md5);
    });

    test('uppercase hex is normalized to lowercase', () {
      expect(parseArtifactPath('/artifact/${md5.toUpperCase()}'), md5);
    });

    test('non-artifact paths yield null', () {
      expect(parseArtifactPath('/'), isNull);
      expect(parseArtifactPath('/favorites'), isNull);
      expect(parseArtifactPath('/artifact'), isNull);
      expect(parseArtifactPath('/artifact/'), isNull);
      expect(parseArtifactPath('/mcp'), isNull);
    });

    test('wrong-length or non-hex md5 yields null', () {
      expect(parseArtifactPath('/artifact/abc123'), isNull); // too short
      expect(parseArtifactPath('/artifact/$md5' 'a'), isNull); // too long
      expect(parseArtifactPath('/artifact/z${md5.substring(1)}'), isNull);
    });
  });

  group('artifactPath', () {
    test('round-trips through the parser', () {
      expect(parseArtifactPath(artifactPath(md5)), md5);
    });

    test('the shape is /artifact/<md5>', () {
      expect(artifactPath(md5), '/artifact/$md5');
    });
  });

  group('NullArtifactUrlRouter', () {
    test('is inert and never names an artifact', () {
      const NullArtifactUrlRouter router = NullArtifactUrlRouter();
      expect(router.md5InCurrentLocation(), isNull);
      router.pushArtifact(md5); // no-op, must not throw
      router.onPop((final String? md5) => fail('must never fire'));
      router.dispose();
    });
  });

  group('scaffold deep-link wiring', () {
    // The scaffold build reads AppConfig (platform flags, isLoggedIn,
    // photoURL); the mock auth keeps it off the real singleton.
    AppConfig.instance = AppConfig.forTesting();
    AppConfig.setMockServices(auth: FakeFirebaseAuth());

    late FakeLoreRepo repo;
    late LoreController controller;

    setUp(() {
      repo = FakeLoreRepo()
        ..artifactToReturn =
            Artifact(path: 'hello-world.txt', md5sum: md5, sha256: 'sha');
      controller = LoreController(repo: repo);
    });
    tearDown(() => controller.dispose);

    Future<FakeArtifactUrlRouter> pumpScaffold(
        final WidgetTester tester, final FakeArtifactUrlRouter router) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LoreScaffoldWidget(controller: controller, urlRouter: router),
      ));
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets(
        'startup restores the artifact named in the URL '
        '(refresh keeps the selection)', (final WidgetTester tester) async {
      final FakeArtifactUrlRouter router =
          FakeArtifactUrlRouter(initialMd5: md5);
      await pumpScaffold(tester, router);
      // The deep-linked artifact loaded...
      expect(controller.artifact?.md5sum, md5);
      // ...and no redundant URL push (the bar already says it).
      expect(router.pushed, isEmpty);
    });

    testWidgets('selecting an artifact pushes its URL',
        (final WidgetTester tester) async {
      final FakeArtifactUrlRouter router = FakeArtifactUrlRouter();
      await pumpScaffold(tester, router);
      await controller.select(md5);
      await tester.pumpAndSettle();
      expect(router.pushed, <String>[md5]);
    });

    testWidgets('a selection matching the URL does not re-push',
        (final WidgetTester tester) async {
      final FakeArtifactUrlRouter router =
          FakeArtifactUrlRouter(initialMd5: md5);
      await pumpScaffold(tester, router);
      // Re-selecting the same artifact (e.g. from favorites) must not add
      // a duplicate history entry.
      await controller.select(md5);
      await tester.pumpAndSettle();
      expect(router.pushed, isEmpty);
    });

    testWidgets('back/forward re-selects the popped artifact',
        (final WidgetTester tester) async {
      final FakeArtifactUrlRouter router = FakeArtifactUrlRouter();
      await pumpScaffold(tester, router);
      router.simulatePop(md5);
      await tester.pumpAndSettle();
      expect(controller.artifact?.md5sum, md5);
      // A pop never pushes — the browser already moved the bar.
      expect(router.pushed, isEmpty);
    });

    testWidgets('popping to a non-artifact path keeps the current artifact',
        (final WidgetTester tester) async {
      final FakeArtifactUrlRouter router = FakeArtifactUrlRouter();
      await pumpScaffold(tester, router);
      await controller.select(md5);
      await tester.pumpAndSettle();
      router.simulatePop(null); // back to '/'
      await tester.pumpAndSettle();
      // v1 has no "clear selection": the artifact stays visible.
      expect(controller.artifact?.md5sum, md5);
    });
  });
}
