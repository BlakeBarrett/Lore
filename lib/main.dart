import 'dart:async';
import 'dart:io';

import 'package:lore/app_config.dart';
import 'package:lore/deployment_gate.dart';
import 'package:lore/lore_app.dart';
import 'package:lore/lore_console.dart';
import 'package:lore/repo/firebase_lore_repo.dart';
import 'package:lore/startup_error.dart';
import 'package:desktop_window/desktop_window.dart' as window_size;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';

/// Default desktop window size for the app.
const Size kDefaultWindowSize = Size(800, 1000);

/// True once [runApp] has been called with the real app; boot failures
/// before that render [StartupErrorScreen] instead of a white page
/// (owner report 2026-12-13: Firefox Focus on iOS showed bare white).
bool _booted = false;

void main(final List<String> args) {
  runZonedGuarded<Future<void>>(
    () => _main(args),
    (final Object error, final StackTrace stack) {
      if (!_booted) {
        _showStartupError(error, stack);
      } else {
        // Post-boot: the app is up; log rather than replace the UI.
        debugPrint('uncaught async error: $error\n$stack');
      }
    },
  );
}

void _showStartupError(final Object error, final StackTrace stack) {
  _booted = true;
  WidgetsFlutterBinding.ensureInitialized();
  runApp(StartupErrorScreen(error: error, stack: stack));
}

Future<void> _main(final List<String> args) async {
  debugPrint('main(args[]) = $args');

  // Preserve splash screen while Flutter is initializing.
  // Skipped on web: flutter_native_splash is configured `web: false` in
  // pubspec.yaml, so removeSplashFromWeb() is not injected and the platform
  // channel calls throw PlatformException in the browser.
  final WidgetsBinding widgetsBinding =
      WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);
  }

  bool isDesktop = false;
  try {
    isDesktop = Platform.isWindows ||
        Platform.isLinux ||
        Platform.isFuchsia ||
        Platform.isMacOS;
  } catch (e) {
    debugPrint('$e');
  }

  await AppConfig.init(desktop: isDesktop);

  if (args.isEmpty) {
    if (isDesktop) {
      try {
        await window_size.DesktopWindow.setWindowSize(kDefaultWindowSize);
      } catch (e) {
        debugPrint('$e');
      }
    }
    // Deployment access policy for THIS origin (dev lock screen). Web
    // only; null (unlocked) when the probe fails or the deployment is
    // open — the server-side uid gate is the actual enforcement.
    final gate = await DeploymentGate.fetch();
    _booted = true;
    runApp(LoreApp(gate: gate));
  } else {
    LoreConsole.api = FirebaseLoreRepo();
    await LoreConsole(args).done;
  }
}
