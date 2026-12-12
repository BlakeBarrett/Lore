// Account-deletion confirmation UI.
//
// The dialog is deliberately blunt: the owner's Firestore rules make
// remarks immutable and non-deletable (see firestore.rules — remarks
// survive even account deletion), so a user consenting to "delete my
// account" must first read, in plain words, that their posted remarks
// remain public and attributed to their account identifier forever. The
// actual deletion sequence (favorites first, then the Firebase Auth user)
// lives in [LoreController.deleteAccount]; this file only gates it.

import 'package:flutter/material.dart';

import 'l10n/app_localizations.dart';

/// Shows the destructive-action confirmation dialog. Resolves true only
/// when the user explicitly taps "Delete account"; false on Cancel or when
/// the dialog is dismissed any other way (barrier, back).
Future<bool> showAccountDeletionConfirmation(final BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (final BuildContext dialogContext) {
      final dialogL10n = AppLocalizations.of(dialogContext)!;
      return AlertDialog(
        title: Text(dialogL10n.deleteAccountDialogTitle),
        content: SingleChildScrollView(
          child: Text(dialogL10n.deleteAccountDialogBody),
        ),
        actions: [
          TextButton(
            // Focus lands here first: the safe choice is the default.
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogL10n.deleteAccountCancelButton),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: Text(dialogL10n.deleteAccountConfirmButton),
          ),
        ],
      );
    },
  );
  // Any non-true result (dismissed route, null) is a decline.
  return confirmed == true;
}
