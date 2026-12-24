import 'package:flutter/material.dart';

/// Visible fallback when startup throws (owner report 2026-12-13: the app
/// showed a bare white page in Firefox Focus on iOS with no way to see
/// why). A silent white page is undiagnosable from a phone; this screen
/// renders the failure so it can be read, screenshotted, or copied.
///
/// Deliberately dependency-free: no Firebase, no controller — whatever
/// broke at boot cannot break this.
class StartupErrorScreen extends StatelessWidget {
  const StartupErrorScreen({super.key, required this.error, this.stack});

  final Object error;
  final StackTrace? stack;

  @override
  Widget build(final BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.error_outline, size: 48),
                const SizedBox(height: 16),
                Text(
                  'Lore could not start',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                SelectableText(
                  '$error',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (stack != null) ...[
                  const SizedBox(height: 12),
                  SelectableText(
                    '$stack',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'This screen means the app failed before it could render. '
                  'The text above is the actual error — sharing it is the '
                  'fastest way to get this fixed.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
