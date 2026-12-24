// In-app privacy policy screen.
//
// POLICY TEXT IS A DRAFT FOR OWNER REVIEW: the section bodies live in
// lib/l10n/app_en.arb (keys prefixed `privacy`). Before launch the owner
// must (1) set the real effective date (`privacyEffectiveDate`),
// (2) replace the `[OWNER CONTACT EMAIL — to be added before launch]`
// placeholder in `privacyContactBody`, and (3) confirm the region wording
// in `privacyStorageBody` against the project's actual Firestore location.
// The plain disclosure that posted remarks are permanent and survive
// account deletion (`privacyRetentionBody`) mirrors the immutable-remarks
// Firestore rules and must stay aligned with them.
//
// The policy is an SPA screen reached via Navigator (drawer + sign-in
// screen links), not a hosted path: firebase.json rewrites every route to
// index.html, so a URL like /privacy would only ever render the app shell.

import 'package:flutter/material.dart';

import 'l10n/app_localizations.dart';

/// A single policy section: localized heading + localized body paragraph.
class _PolicySection {
  const _PolicySection(this.heading, this.body);

  final String heading;
  final String body;
}

/// The privacy policy as a scrollable screen with its own app bar.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  /// Pushes the policy onto the nearest navigator (SPA route — the same
  /// mechanism the sign-in screen uses; see file header for why not a
  /// hosting path).
  static void show(final BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (final _) => const PrivacyPolicyScreen(),
    ));
  }

  @override
  Widget build(final BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final sections = <_PolicySection>[
      _PolicySection(l10n.privacyCollectionHeading, l10n.privacyCollectionBody),
      _PolicySection(l10n.privacyPurposeHeading, l10n.privacyPurposeBody),
      _PolicySection(l10n.privacyStorageHeading, l10n.privacyStorageBody),
      _PolicySection(
          l10n.privacyAuthProviderHeading, l10n.privacyAuthProviderBody),
      _PolicySection(l10n.privacyRetentionHeading, l10n.privacyRetentionBody),
      _PolicySection(l10n.privacyAdsHeading, l10n.privacyAdsBody),
      _PolicySection(l10n.privacySecurityHeading, l10n.privacySecurityBody),
      _PolicySection(l10n.privacyContactHeading, l10n.privacyContactBody),
    ];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).primaryColor,
        iconTheme: Theme.of(context).primaryIconTheme,
        title: Text(
          l10n.privacyPolicy,
          overflow: TextOverflow.fade,
          style: Theme.of(context).primaryTextTheme.titleLarge,
        ),
      ),
      body: SafeArea(
        child: Center(
          // Reading measure: cap line length for comfortable reading
          // (WCAG 1.4.8 visual presentation).
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.privacyEffectiveDate,
                      style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 16),
                  SelectableText(l10n.privacyIntro,
                      style: Theme.of(context).textTheme.bodyLarge),
                  for (final section in sections) ...[
                    const SizedBox(height: 24),
                    // Headings are real headers for screen-reader navigation
                    // (WCAG 1.3.1 / 2.4.6).
                    Semantics(
                      header: true,
                      child: Text(section.heading,
                          style: Theme.of(context).textTheme.titleLarge),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(section.body,
                        style: Theme.of(context).textTheme.bodyLarge),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
