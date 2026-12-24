import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'app_config.dart';
import 'deployment_gate.dart';
import 'l10n/app_localizations.dart';

/// Full-screen front door for a LOCKED (dev) deployment: shown in place of
/// the whole app until [DeploymentGate.permits] passes for the signed-in
/// user. Strangers (and the silent anonymous session every guest gets) meet
/// a Google sign-in button; a signed-in account that is not allowlisted is
/// told so plainly and offered sign-out.
///
/// Dev-only by construction: prod answers `/v1/gate` with `locked: false`,
/// so this widget can never render there (owner decision 2026-12-13). The
/// server-side uid gate on /v1 + /mcp is the actual enforcement — this is
/// the friendly layer in front of it.
///
/// [onSignIn]/[onSignOut] are test seams defaulting to the real
/// [AppConfig] flows; after a successful sign-in the parent rebuilds from
/// the auth stream (the controller's session update), so no navigation
/// happens here.
class DevLockScreen extends StatefulWidget {
  const DevLockScreen({
    super.key,
    required this.gate,
    required this.user,
    this.onSignIn,
    this.onSignOut,
  });

  final DeploymentGate gate;

  /// The current Firebase user, or null when signed out.
  final User? user;

  final Future<void> Function()? onSignIn;
  final Future<void> Function()? onSignOut;

  @override
  State<DevLockScreen> createState() => _DevLockScreenState();
}

class _DevLockScreenState extends State<DevLockScreen> {
  bool _busy = false;
  bool _failed = false;

  /// Signed-out and the silent anonymous guest session both count as
  /// "not signed in" — they get the sign-in button, not the denial notice.
  bool get _wantsSignIn => widget.user == null || widget.user!.isAnonymous;

  Future<void> _run(final Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await action();
    } catch (e) {
      // Popup closed / network blip: stay on the lock screen with a retry
      // hint. Success needs no handling here — the auth stream flips the
      // parent's gate check on the next frame.
      debugPrint('Dev lock screen action failed: $e');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.lock_outline,
                    size: 56, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text(l10n?.appTitle ?? 'Lore',
                    style: theme.textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text(
                  l10n?.devLockedTitle ?? 'Private development environment',
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Text(
                  _wantsSignIn
                      ? (l10n?.devLockedSignInBody ??
                          'This deployment is invite-only. Sign in with an '
                              'allowlisted Google account to continue.')
                      : (l10n?.devLockedDeniedBody ??
                          'The signed-in account is not on this '
                              'deployment\'s allowlist.'),
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                if (_failed) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    l10n?.signInFailed ?? 'Sign-in failed. Please try again.',
                    style: TextStyle(color: theme.colorScheme.error),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 24),
                if (_wantsSignIn)
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () =>
                            _run(widget.onSignIn ?? AppConfig.signInWithGoogle),
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.login),
                    label: Text(_busy
                        ? (l10n?.signInBusy ?? 'Signing in...')
                        : (l10n?.signInWithGoogle ?? 'Sign in with Google')),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(widget.onSignOut ?? AppConfig.signOut),
                    icon: const Icon(Icons.logout),
                    label: Text(l10n?.logout ?? 'Logout'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
