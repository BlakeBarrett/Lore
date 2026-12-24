// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get helloWorld => 'Hello World!';

  @override
  String get browseForFile => 'Browse for file';

  @override
  String get searchByMd5OrURL => 'Search by hash or URL';

  @override
  String get searchLabel => 'Search';

  @override
  String get addToFavorites => 'Add to favorites';

  @override
  String get removeFromFavorites => 'Remove from favorites';

  @override
  String get addRemark => 'Add a remark';

  @override
  String get postDisclosure =>
      'Posting makes this hash, its metadata, and your remark public — Lore has no private artifacts or team spaces. The first name given to a new artifact is fixed, and remark text cannot be edited after posting.';

  @override
  String get agentBadgeLabel => 'Agent';

  @override
  String get searchOpenTooltip => 'Open search';

  @override
  String get searchCloseTooltip => 'Close search';

  @override
  String get searchClearTooltip => 'Clear search';

  @override
  String get deleteRemarkIrreversible => 'This cannot be undone.';

  @override
  String get logout => 'Logout';

  @override
  String get author => 'Author';

  @override
  String get timeStamp => 'Time Stamp';

  @override
  String get appTitle => 'Lore';

  @override
  String get authenticate => 'Authenticate';

  @override
  String get signInWithGoogle => 'Sign in with Google';

  @override
  String get signInBusy => 'Signing in...';

  @override
  String get signInFailed => 'Sign-in failed. Please try again.';

  @override
  String get avatarsByGravatar => 'Avatars by Gravatar';

  @override
  String get avatarFromGoogle => 'Profile photo from your Google account';

  @override
  String get openSourceNote => 'Lore is Open Source, available on GitHub.';

  @override
  String get copyright => 'Lore (c) 2024 Blake Barrett.';

  @override
  String get aboutLore => 'About Lore';

  @override
  String get addRemarkTooltip => 'Add a remark...';

  @override
  String get loginPrompt => 'Login to add a remark.\nClick to login.';

  @override
  String get signIn => 'Sign in';

  @override
  String get errorLoading => 'Could not load.';

  @override
  String get errorSaving => 'Could not save. Please try again.';

  @override
  String get noRemarksYet => 'No remarks yet.';

  @override
  String get noFavoritesYet => 'No favorite artifacts yet.';

  @override
  String get authorLabel => 'Author';

  @override
  String get loadingArtifact => 'Working...';

  @override
  String get errorAuth => 'Authentication failed. Please try again.';

  @override
  String imagePreviewLabel(String name) {
    return '$name preview';
  }

  @override
  String get artifactNotFound => 'No artifact with that hash was found.';

  @override
  String get beTheFirstTitle => 'Be the first to tell this story';

  @override
  String get beTheFirstBody =>
      'Nothing is recorded for this hash yet. Write the first remark and this artifact\'s history begins here — the record is created by your remark.';

  @override
  String get signInToFavorites => 'Please sign in to favorite artifacts.';

  @override
  String get appEmptyTitle => 'Nothing open yet';

  @override
  String get appEmptyBody =>
      'Choose a file or paste a hash above to read the remarks people left on it — hashing happens on your device and the file itself is never uploaded. Drag-and-drop works too.';

  @override
  String get appEmptyExample => 'Open the example';

  @override
  String get privacyPolicy => 'Privacy Policy';

  @override
  String get privacyEffectiveDate => 'Last updated: December 20, 2026';

  @override
  String get privacyIntro =>
      'Lore is a small app for having conversations about files. This policy explains what Lore stores about you, why, where, and for how long.';

  @override
  String get privacyCollectionHeading => 'What we collect';

  @override
  String get privacyCollectionBody =>
      'When you sign in with Google, Lore receives your name, email address, and profile photo from your Google account through Firebase Authentication. When you use the app, Lore stores what you post: the file metadata you open (the file itself is never uploaded — only its hash and name), the remarks you write, and the artifacts you mark as favorites.';

  @override
  String get privacyPurposeHeading => 'Why we collect it';

  @override
  String get privacyPurposeBody =>
      'Your account identity is used only to attribute your posts, show you your own favorites, and keep your session signed in. Posted remarks are public — the app\'s whole purpose is a shared conversation around a file. Favorites are different: they are your private shortlist, readable only by you.';

  @override
  String get privacyStorageHeading => 'Where your data is stored';

  @override
  String get privacyStorageBody =>
      'Authentication data lives in Firebase Authentication and your posts live in Cloud Firestore, both operated by Google in the Google Cloud region selected for this project when its database was created (a choice fixed for the life of the project). Lore does not replicate your data to any other provider.';

  @override
  String get privacyAuthProviderHeading => 'Signing in with Google';

  @override
  String get privacyAuthProviderBody =>
      'Sign-in is handled by Google via Firebase Authentication. When you sign in, Google shares your name, email address, and profile photo with Lore; your Google password is never visible to Lore. Your avatar is your Google profile photo; if it is unavailable, a Gravatar image derived from your email address is shown instead.';

  @override
  String get privacyRetentionHeading => 'How long we keep it';

  @override
  String get privacyRetentionBody =>
      'Your account and its favorites exist until you delete your account (menu → Delete account), which removes your sign-in credentials and all of your favorites. Remarks: once posted, a remark can never be edited. You may delete your own remarks at any time; nobody else can. IMPORTANT: if you delete your account, remarks you posted are NOT deleted with it — they remain publicly visible, attributed to your account\'s user ID, after your account is gone.';

  @override
  String get privacyAdsHeading => 'No ads, no third-party analytics';

  @override
  String get privacyAdsBody =>
      'Lore shows no ads and runs no third-party analytics or tracking scripts. The operator may add crash reporting (Firebase Crashlytics) to collect technical error reports — device and stack-trace information, not your posts or browsing — when that service is enabled.';

  @override
  String get privacySecurityHeading => 'Security';

  @override
  String get privacySecurityBody =>
      'Lore\'s database enforces access rules on every read and write: favorites are readable and deletable only by their owner, remarks can only be posted under your own identity and deleted only by their author, and the app\'s keys are restricted to this site. No system is perfect, so please treat anything you post as public.';

  @override
  String get privacyContactHeading => 'Contact';

  @override
  String get privacyContactBody =>
      'Questions about this policy or your data: contact the site operator at [OWNER CONTACT EMAIL — to be added before launch].';

  @override
  String get deleteAccount => 'Delete account';

  @override
  String get deleteAccountDialogTitle => 'Delete your account?';

  @override
  String get deleteAccountDialogBody =>
      'This permanently deletes your sign-in and all of your favorites. It cannot be undone.\n\nYour posted remarks are NOT deleted: they remain permanently, attributed to your account\'s user ID, and will stay visible to everyone after your account is gone.';

  @override
  String get deleteAccountConfirmButton => 'Delete account';

  @override
  String get deleteAccountCancelButton => 'Cancel';

  @override
  String get deleteRemarkTooltip => 'Delete your remark';

  @override
  String get deleteRemarkTitle => 'Delete your remark?';

  @override
  String get deleteRemarkConfirmButton => 'Delete';

  @override
  String get deleteRemarkCancelButton => 'Cancel';

  @override
  String get remarkDeleteFailed =>
      'Could not delete your remark. Please try again.';

  @override
  String get remarkDeleteOnlyOwn => 'You can only delete your own remarks.';

  @override
  String get accountDeleted => 'Your account has been deleted.';

  @override
  String get accountDeleteFailed =>
      'Could not delete your account. Please try again.';

  @override
  String get accountDeleteRequiresRecentLogin =>
      'For security, deleting your account requires a recent sign-in. Please sign out, sign back in, and try again.';

  @override
  String get devLockedTitle => 'Private development environment';

  @override
  String get devLockedSignInBody =>
      'This deployment is invite-only. Sign in with an allowlisted Google account to continue.';

  @override
  String get devLockedDeniedBody =>
      'The signed-in account is not on this deployment\'s allowlist.';

  @override
  String get agentTokens => 'Agent tokens';

  @override
  String get agentTokensIntro =>
      'Agent tokens let your scripts and AI agents post remarks on artifacts through the Lore API and MCP server, as an identity you name. Each token acts as your agent: remarks it posts are stamped with its name and are permanent.';

  @override
  String get agentTokensEmpty =>
      'You have no agent tokens yet. Create one to let a script or agent post remarks as you.';

  @override
  String get agentTokensNew => 'New agent token';

  @override
  String get agentTokensNameLabel => 'Name';

  @override
  String get agentTokensSlugLabel => 'Slug';

  @override
  String get agentTokensCreate => 'Create token';

  @override
  String get agentTokensShownOnce =>
      'Copy this token now — it is shown only once and cannot be recovered. Keep it secret: anyone holding it can post remarks as this agent.';

  @override
  String get agentTokensCopy => 'Copy token';

  @override
  String get agentTokensCopied => 'Token copied to the clipboard.';

  @override
  String get agentTokensRevoke => 'Revoke';

  @override
  String get agentTokensRevokeConfirmTitle => 'Revoke this agent token?';

  @override
  String get agentTokensRevokeConfirmBody =>
      'The token stops working immediately for your scripts and agents. Remarks it already posted stay as they are. This cannot be undone.';

  @override
  String get agentTokensRevoked => 'Revoked';

  @override
  String get agentTokensSlugHint =>
      'Lowercase letters, numbers and dashes (2-32 characters), e.g. my-script';

  @override
  String get agentTokensNameHint =>
      'A human-friendly label for your list, e.g. \"Release Notes Bot\". Scripts never see it.';

  @override
  String get agentTokensNamingHelp =>
      'Naming: the Name is a cosmetic label for your own list — there is no rename, so issue a fresh token instead. The Slug is the agent\'s permanent identity: every remark it posts is stamped agent:<slug>, and the slug is the token\'s address in the API. Pick something stable and descriptive (e.g. \"docs-bot\"). Slugs must be unique — an agent\'s slug, even a revoked one, can never be reused.';

  @override
  String get cancel => 'Cancel';

  @override
  String get close => 'Close';
}
