import 'package:lore/artifact.dart';
import 'package:lore/md5_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:url_launcher/url_launcher_string.dart';
import 'package:lore/l10n/app_localizations.dart';

/// Avatar diameter in the drawer header (also the Gravatar request size).
const double _kAvatarSize = 100.0;

/// Lore source/release page, linked from the drawer footer.
const String _kGitHubUrl = 'https://github.com/BlakeBarrett/Lore';

Future<void> _launchGitHub() async {
  if (await canLaunchUrlString(_kGitHubUrl)) {
    await launchUrlString(_kGitHubUrl);
  } else {
    // Surface the failure (review follow-up): a silent no-op made broken
    // link handlers undiagnosable. No user-facing dialog at this size.
    debugPrint('Could not launch $_kGitHubUrl');
  }
}

class DrawerWidget extends StatelessWidget {
  const DrawerWidget(
      {super.key,
      this.userEmail = '',
      this.userPhotoUrl = '',
      this.authenticated = true,
      required this.favorites,
      required this.onLogout,
      required this.onShowAuthWidget,
      required this.onShowArtifact,
      required this.onShowPrivacyPolicy,
      required this.onShowAgentTokens,
      required this.onRequestDeleteAccount});

  /// True when a REAL (non-anonymous) account is signed in — drives the
  /// header (account email vs. the sign-in affordance) and the account
  /// actions (logout / agent tokens / deletion). Anonymous guests pass
  /// false so they see the sign-in path, not account management the server
  /// would reject anyway (AppConfig.isRealUser).
  final bool authenticated;
  final String? userEmail;

  /// Profile photo of the signed-in user (Google account photo via Firebase
  /// Auth). Preferred over the Gravatar fallback when non-empty.
  final String? userPhotoUrl;
  final List<Artifact> favorites;
  final void Function() onLogout;
  final void Function() onShowAuthWidget;
  final void Function(Artifact artifact) onShowArtifact;

  /// Opens the in-app privacy policy screen (available to everyone,
  /// signed-out users included — it's what they're consenting to).
  final void Function() onShowPrivacyPolicy;

  /// Opens the agent-token management screen (owner decision 2026-12-14:
  /// issued tokens let scripts/agents post remarks as a named identity).
  final void Function() onShowAgentTokens;

  /// Starts the account-deletion flow (host shows the confirmation
  /// dialog; the drawer itself never deletes anything).
  final void Function() onRequestDeleteAccount;

  List<Widget> getFavoriteWidgets(
      final BuildContext context, final List<Artifact> favorites) {
    final List<Widget> widgets = <Widget>[];
    for (final Artifact artifact in favorites) {
      widgets.add(ListTile(
        leading: Icon(Icons.favorite, color: Theme.of(context).primaryColor),
        title:
            Text(artifact.name, style: Theme.of(context).textTheme.bodyLarge),
        onTap: () => onShowArtifact(artifact),
      ));
    }
    return widgets;
  }

  /// Opens the about dialog from a plain ListTile so the row matches the
  /// drawer's other rows (AboutListTile brought its own padding/typography —
  /// owner report 2026-12-13: the drawer read as disjointed).
  void _showAbout(final BuildContext context, final AppLocalizations? l10n) {
    showAboutDialog(
      context: context,
      applicationName: l10n?.appTitle ?? 'Lore',
      children: <Widget>[
        Semantics(
          button: true,
          label: l10n?.openSourceNote,
          child: GestureDetector(
            onTap: _launchGitHub,
            child: Image.asset('assets/Lore_app_icon.png',
                width: _kAvatarSize,
                height: _kAvatarSize,
                semanticLabel: l10n?.appTitle),
          ),
        ),
        Text(l10n?.copyright ?? ''),
        Text(l10n?.openSourceNote ?? ''),
        Semantics(
          link: true,
          child: GestureDetector(
            onTap: _launchGitHub,
            child: const Text(_kGitHubUrl),
          ),
        ),
      ],
    );
  }

  /// Avatar for the drawer header, in priority order (owner decision
  /// 2026-12-13: sign-in is Google-only, so the Google profile photo IS the
  /// account's avatar):
  /// 1. the Google photoURL Firebase carries from the account;
  /// 2. a Gravatar derived from the email (accounts without a photo, or a
  ///    photo that fails to load);
  /// 3. the generic account icon (signed out / anonymous guests).
  Widget getAvatarFor(
      final String? email, final String? photoUrl, final BuildContext context) {
    if (photoUrl != null && photoUrl.isNotEmpty) {
      final AppLocalizations? l10n = AppLocalizations.of(context);
      final String label =
          l10n?.avatarFromGoogle ?? 'Profile photo from your Google account';
      return ClipOval(
        child: Tooltip(
          message: label,
          child: Image.network(
            photoUrl,
            fit: BoxFit.cover,
            width: _kAvatarSize,
            height: _kAvatarSize,
            // WCAG 1.1.1: the avatar stands in for the account identity.
            semanticLabel: label,
            // A broken/unreachable Google photo must not leave a blank
            // header: fall through to the Gravatar/icon chain.
            errorBuilder: (final _, final __, final ___) =>
                _fallbackAvatarFor(email, context),
          ),
        ),
      );
    }
    return _fallbackAvatarFor(email, context);
  }

  /// Gravatar (when an email exists) or the generic icon.
  Widget _fallbackAvatarFor(final String? email, final BuildContext context) {
    if (email == null || email.isEmpty) {
      return Icon(Icons.account_circle,
          size: _kAvatarSize, color: Theme.of(context).primaryIconTheme.color);
    }
    return ClipOval(
      child: Tooltip(
        message: AppLocalizations.of(context)?.avatarsByGravatar,
        child: Image.network(
          'https://www.gravatar.com/avatar/'
          '${md5SumFor(email)}?s=${_kAvatarSize.toInt()}',
          fit: BoxFit.cover,
          width: _kAvatarSize,
          height: _kAvatarSize,
          // WCAG 1.1.1: the avatar stands in for the account identity.
          semanticLabel: AppLocalizations.of(context)?.avatarsByGravatar,
        ),
      ),
    );
  }

  @override
  Widget build(final BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    return Drawer(
      backgroundColor: Theme.of(context).drawerTheme.backgroundColor,
      child: ListView(
        padding: EdgeInsets.zero,
        shrinkWrap: false,
        children: [
          // WCAG 2.1.1/4.1.2: when unauthenticated the header is the sign-in
          // control — make it focusable (focus node + keyboard activation)
          // and announce it as a labelled button.
          Semantics(
            button: !authenticated,
            label: (!authenticated) ? l10n?.signIn : null,
            child: Focus(
              canRequestFocus: !authenticated,
              onKeyEvent: (final node, final event) {
                if (!authenticated &&
                    event is KeyDownEvent &&
                    (event.logicalKey == LogicalKeyboardKey.enter ||
                        event.logicalKey == LogicalKeyboardKey.space)) {
                  onShowAuthWidget();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: DrawerHeader(
                  decoration: BoxDecoration(
                    color: Theme.of(context).primaryColor,
                  ),
                  child: InkWell(
                      onTap: () => authenticated ? null : onShowAuthWidget(),
                      child: Center(
                          child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                            getAvatarFor(userEmail, userPhotoUrl, context),
                            const SizedBox(height: 8),
                            // Signed-out visitors get a visible call-to-action
                            // instead of an empty text row under the avatar.
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                  authenticated
                                      ? (userEmail ?? '')
                                      : (l10n?.signIn ?? ''),
                                  style: Theme.of(context)
                                      .primaryTextTheme
                                      .titleSmall),
                            )
                          ])))),
            ),
          ),
          const Divider(height: 1, thickness: 1),
          if (favorites.isEmpty)
            ListTile(
              enabled: false,
              leading: Icon(Icons.favorite_border,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
              title: Text(
                l10n?.noFavoritesYet ?? '',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          else
            ListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: getFavoriteWidgets(context, favorites),
            ),
          const Divider(height: 1, thickness: 1),
          // Every action row carries a leading icon so titles align on one
          // edge (owner report 2026-12-13: staggered left edges read as
          // disjointed).
          ListTile(
            enabled: authenticated,
            leading: const Icon(Icons.logout),
            title: Text(AppLocalizations.of(context)!.logout),
            onTap: () {
              Navigator.of(context).pop(context);
              onLogout();
            },
          ),
          // Agent tokens: issue/revoke the bearer tokens that let the
          // user's scripts and AI agents post remarks (server refuses
          // anonymous sessions, so the row needs a signed-in account).
          ListTile(
            enabled: authenticated,
            leading: const Icon(Icons.smart_toy_outlined),
            title: Text(l10n?.agentTokens ?? 'Agent tokens'),
            onTap: () {
              Navigator.of(context).pop(context);
              onShowAgentTokens();
            },
          ),
          // Privacy policy: reachable by everyone, including signed-out
          // visitors (the sign-in screen links here too).
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: Text(l10n?.privacyPolicy ?? 'Privacy Policy'),
            onTap: () {
              Navigator.of(context).pop(context);
              onShowPrivacyPolicy();
            },
          ),
          // Destructive action, styled as such (WCAG 1.4.1: icon + text,
          // not color alone). Enabled only while signed in.
          ListTile(
            enabled: authenticated,
            leading: Icon(
              Icons.delete_forever,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              l10n?.deleteAccount ?? 'Delete account',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            onTap: () {
              Navigator.of(context).pop(context);
              onRequestDeleteAccount();
            },
          ),
          const Divider(height: 1, thickness: 1),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(l10n?.aboutLore ?? 'About Lore'),
            onTap: () => _showAbout(context, l10n),
          ),
        ],
      ),
    );
  }
}
