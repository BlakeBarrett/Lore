import 'package:lore/app_config.dart';
import 'package:lore/l10n/app_localizations.dart';
import 'package:lore/privacy_policy_screen.dart';
import 'package:flutter/material.dart';

/// The v1 sign-in screen: Google Sign-In is the ONLY auth method.
///
/// The widget owns the interactive loop — busy state while the OAuth popup is
/// pending, route close on success, and a localized error SnackBar on failure
/// (the user stays on the screen, signed out). The callback itself only talks
/// to the backend; LoreController reacts to the resulting sign-in through the
/// FirebaseAuth auth-state stream already wired in `lore_app.dart`.
class AuthWidget extends StatefulWidget {
  const AuthWidget({
    super.key,
    required this.onSignInWithGoogle,
  });

  /// Starts the Google sign-in flow. Throws (or completes with an error) if
  /// the popup was cancelled or the provider rejected the sign-in — the
  /// widget then re-enables the button and shows the error SnackBar.
  final Future<void> Function() onSignInWithGoogle;

  @override
  State<StatefulWidget> createState() => _AuthWidgetState();

  /// Presents the sign-in route. Kept under its historical name: callers
  /// (drawer, remark FAB) just want "show the sign-in flow".
  static void showFirebaseAuthWidget(final BuildContext context) {
    Navigator.of(context).push(PageRouteBuilder(
      transitionsBuilder: (final BuildContext context,
          final Animation<double> animation,
          final Animation<double> secondaryAnimation,
          final Widget child) {
        const begin = Offset(-1.0, 0.0);
        const end = Offset.zero;
        const curve = Curves.ease;

        var tween =
            Tween(begin: begin, end: end).chain(CurveTween(curve: curve));

        return SlideTransition(
          position: animation.drive(tween),
          child: child,
        );
      },
      pageBuilder: (final BuildContext context,
          final Animation<double> animation,
          final Animation<double> secondaryAnimation) {
        return Builder(
          builder: (final BuildContext context) => Scaffold(
            backgroundColor: Theme.of(context).colorScheme.surface,
            appBar: AppBar(
              backgroundColor: Theme.of(context).primaryColor,
              iconTheme: Theme.of(context).primaryIconTheme,
              title: Text(
                  AppLocalizations.of(context)?.authenticate ?? 'Authenticate',
                  overflow: TextOverflow.fade,
                  style: Theme.of(context).primaryTextTheme.displaySmall),
            ),
            body: AuthWidget(
              onSignInWithGoogle: () async {
                await AppConfig.signInWithGoogle();
              },
            ),
          ),
        );
      },
    ));
  }
}

class _AuthWidgetState extends State<AuthWidget> {
  /// True while the OAuth popup flow is in flight: the button is disabled and
  /// a busy indicator is shown (WCAG 4.1.3 status + 2.4.3 no double-tap).
  bool _busy = false;

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
    });
    Object? error;
    try {
      await widget.onSignInWithGoogle();
    } catch (e) {
      error = e;
      debugPrint('Google sign-in failed: $e');
    }
    if (!mounted) return;
    if (error == null) {
      // Signed in — the auth-state stream drives the rest of the UI; just
      // dismiss this screen. (Leave _busy set: this State is being dropped.)
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
    });
    // The user stays signed out on this screen with a retry-able button;
    // the SnackBar is the failure announcement (WCAG 4.1.3).
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)?.signInFailed ??
            'Sign-in failed. Please try again.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(final BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: Container(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_busy)
              // Busy announcement for screen readers (WCAG 4.1.3); the
              // spinner itself is decorative next to the label.
              Semantics(
                liveRegion: true,
                label: l10n?.signInBusy ?? 'Signing in…',
                child: const SizedBox.shrink(),
              ),
            FilledButton.icon(
              // WCAG 2.4.3: focus lands on the primary action when the
              // route opens (the privacy link stays a secondary tab stop).
              autofocus: true,
              onPressed: _busy ? null : _signIn,
              icon: _busy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login),
              label: Text(_busy
                  ? l10n?.signInBusy ?? 'Signing in…'
                  : l10n?.signInWithGoogle ?? 'Sign in with Google'),
            ),
            const SizedBox(height: 8),
            // Sign-up disclosure: the policy is one tap from the moment a
            // Google account is about to be shared with us (WCAG 2.4.4 —
            // the link text says where it goes).
            TextButton(
              onPressed: () => PrivacyPolicyScreen.show(context),
              child: Text(l10n?.privacyPolicy ?? 'Privacy Policy'),
            ),
          ],
        ),
      ),
    );
  }
}
