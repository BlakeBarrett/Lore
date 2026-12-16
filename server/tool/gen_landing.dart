// Regenerates the prerendered English landing region of `web/index.html`
// from the canonical template (owner brief 2026-12-16 landing redesign).
//
// Run from the server/ directory after editing the templates or message
// bundle in lib/src/http/lore_i18n*.dart:
//
//   dart run tool/gen_landing.dart
//
// It replaces everything between the <!--LORE-LANDING-START--> /
// <!--LORE-LANDING-END--> markers with landingHtmlFor('en'), so the
// no-JS Firebase-Hosting face of the bundle can never drift from the
// server-rendered locales. The mirror itself is pinned by
// test/lore_i18n_test.dart.

import 'dart:io';

import 'package:lore_server/lore_server.dart';

void main() {
  final index = File('../web/index.html');
  if (!index.existsSync()) {
    stderr.writeln('web/index.html not found — run from server/.');
    exitCode = 1;
    return;
  }
  const startMarker = '<!--LORE-LANDING-START-->';
  const endMarker = '<!--LORE-LANDING-END-->';
  final src = index.readAsStringSync();
  final start = src.indexOf(startMarker);
  final end = src.indexOf(endMarker);
  if (start < 0 || end < start + startMarker.length) {
    stderr.writeln('LORE-LANDING markers not found in web/index.html.');
    exitCode = 1;
    return;
  }
  final landing = landingHtmlFor('en');
  final out = '${src.substring(0, start + startMarker.length)}\n    '
      '$landing\n    ${src.substring(end)}';
  index.writeAsStringSync(out);
  stdout.writeln('web/index.html landing region regenerated.');
}