import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// The conventional newborn programmer greeting
  ///
  /// In en, this message translates to:
  /// **'Hello World!'**
  String get helloWorld;

  /// Text for browse file button
  ///
  /// In en, this message translates to:
  /// **'Browse for file'**
  String get browseForFile;

  /// Hint text for search bar (owner 2026-12-14: advertise "hash", never a specific algorithm)
  ///
  /// In en, this message translates to:
  /// **'Search by hash or URL'**
  String get searchByMd5OrURL;

  /// Visible label for the search control (external review 2026-12-20: icon-only controls need a visible label, not just a tooltip)
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get searchLabel;

  /// Button label for adding to favorites
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get addToFavorites;

  /// Button label for removing from favorites
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get removeFromFavorites;

  /// Hint text for adding a remark
  ///
  /// In en, this message translates to:
  /// **'Add a remark'**
  String get addRemark;

  /// Persistent pre-post disclosure next to the remark field (external review 2026-12-20 §2.3): what becomes public, stated before a post is committed
  ///
  /// In en, this message translates to:
  /// **'Posting makes this hash, its metadata, and your remark public — Lore has no private artifacts or team spaces. The first name given to a new artifact is fixed, and remark text cannot be edited after posting.'**
  String get postDisclosure;

  /// Badge on remarks whose author id starts with agent: — marks an agent-authored contribution
  ///
  /// In en, this message translates to:
  /// **'Agent'**
  String get agentBadgeLabel;

  /// Accessible name for the collapsed search toggle (a11y expert 2026-12-21)
  ///
  /// In en, this message translates to:
  /// **'Open search'**
  String get searchOpenTooltip;

  /// Accessible name for the expanded search toggle
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get searchCloseTooltip;

  /// Accessible name for the search clear button
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get searchClearTooltip;

  /// Irreversibility statement in the author-delete confirmation (a11y/UX expert 2026-12-21)
  ///
  /// In en, this message translates to:
  /// **'This cannot be undone.'**
  String get deleteRemarkIrreversible;

  /// Text for logout button
  ///
  /// In en, this message translates to:
  /// **'Logout'**
  String get logout;

  /// Label for author field
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get author;

  /// No description provided for @timeStamp.
  ///
  /// In en, this message translates to:
  /// **'Time Stamp'**
  String get timeStamp;

  /// The application title
  ///
  /// In en, this message translates to:
  /// **'Lore'**
  String get appTitle;

  /// Title of the sign-in (Google Sign-In) screen
  ///
  /// In en, this message translates to:
  /// **'Authenticate'**
  String get authenticate;

  /// Label for the Google Sign-In button (v1's only sign-in method)
  ///
  /// In en, this message translates to:
  /// **'Sign in with Google'**
  String get signInWithGoogle;

  /// Label shown on the sign-in button while the Google popup is pending
  ///
  /// In en, this message translates to:
  /// **'Signing in...'**
  String get signInBusy;

  /// Error message shown when Google Sign-In fails or is cancelled
  ///
  /// In en, this message translates to:
  /// **'Sign-in failed. Please try again.'**
  String get signInFailed;

  /// Attribution label for avatars provided by Gravatar (fallback when the Google photo is unavailable)
  ///
  /// In en, this message translates to:
  /// **'Avatars by Gravatar'**
  String get avatarsByGravatar;

  /// Tooltip/accessibility label for the drawer avatar sourced from the signed-in user's Google account
  ///
  /// In en, this message translates to:
  /// **'Profile photo from your Google account'**
  String get avatarFromGoogle;

  /// Note indicating Lore is open source on GitHub
  ///
  /// In en, this message translates to:
  /// **'Lore is Open Source, available on GitHub.'**
  String get openSourceNote;

  /// Copyright notice shown in the drawer footer
  ///
  /// In en, this message translates to:
  /// **'Lore (c) 2024 Blake Barrett.'**
  String get copyright;

  /// Title of the drawer row that opens the about dialog
  ///
  /// In en, this message translates to:
  /// **'About Lore'**
  String get aboutLore;

  /// Tooltip text for the add remark control
  ///
  /// In en, this message translates to:
  /// **'Add a remark...'**
  String get addRemarkTooltip;

  /// Prompt shown when the user must login before adding a remark
  ///
  /// In en, this message translates to:
  /// **'Login to add a remark.\nClick to login.'**
  String get loginPrompt;

  /// Label for the sign in control
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// Error message shown when loading fails
  ///
  /// In en, this message translates to:
  /// **'Could not load.'**
  String get errorLoading;

  /// Error message shown when saving fails
  ///
  /// In en, this message translates to:
  /// **'Could not save. Please try again.'**
  String get errorSaving;

  /// Message shown when an artifact has no remarks
  ///
  /// In en, this message translates to:
  /// **'No remarks yet.'**
  String get noRemarksYet;

  /// Message shown when the favorites list is empty
  ///
  /// In en, this message translates to:
  /// **'No favorite artifacts yet.'**
  String get noFavoritesYet;

  /// Accessibility label prefix for the remark author
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get authorLabel;

  /// Loading indicator text while an artifact is being processed
  ///
  /// In en, this message translates to:
  /// **'Working...'**
  String get loadingArtifact;

  /// Error message shown when sign-in or the auth stream fails
  ///
  /// In en, this message translates to:
  /// **'Authentication failed. Please try again.'**
  String get errorAuth;

  /// Accessibility label for the artifact image preview
  ///
  /// In en, this message translates to:
  /// **'{name} preview'**
  String imagePreviewLabel(String name);

  /// Message shown when an explicit MD5 search finds no artifact
  ///
  /// In en, this message translates to:
  /// **'No artifact with that hash was found.'**
  String get artifactNotFound;

  /// Invitation headline when a hash has no artifact yet — an unknown hash is an opening, not a dead end
  ///
  /// In en, this message translates to:
  /// **'Be the first to tell this story'**
  String get beTheFirstTitle;

  /// Invitation body under beTheFirstTitle; explains the first remark mints the artifact record
  ///
  /// In en, this message translates to:
  /// **'Nothing is recorded for this hash yet. Write the first remark and this artifact\'s history begins here — the record is created by your remark.'**
  String get beTheFirstBody;

  /// Feedback when a signed-out user taps the favorite toggle
  ///
  /// In en, this message translates to:
  /// **'Please sign in to favorite artifacts.'**
  String get signInToFavorites;

  /// Headline of the empty state shown when no artifact is open (replaces the old onboarding dummy conversation, external review 2026-12-20)
  ///
  /// In en, this message translates to:
  /// **'Nothing open yet'**
  String get appEmptyTitle;

  /// Body of the no-artifact-open empty state: the lookups plus the on-device hashing guarantee
  ///
  /// In en, this message translates to:
  /// **'Choose a file or paste a hash above to read the remarks people left on it — hashing happens on your device and the file itself is never uploaded. Drag-and-drop works too.'**
  String get appEmptyBody;

  /// Button in the empty state that looks up the public example artifact
  ///
  /// In en, this message translates to:
  /// **'Open the example'**
  String get appEmptyExample;

  /// Drawer/sign-in-screen link to the in-app privacy policy screen
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicy;

  /// Effective/last-updated date line at the top of the privacy policy (keep in sync with the server-rendered /privacy page)
  ///
  /// In en, this message translates to:
  /// **'Last updated: December 20, 2026'**
  String get privacyEffectiveDate;

  /// Privacy policy: intro paragraph
  ///
  /// In en, this message translates to:
  /// **'Lore is a small app for having conversations about files. This policy explains what Lore stores about you, why, where, and for how long.'**
  String get privacyIntro;

  /// Privacy policy: heading for the data-collection section
  ///
  /// In en, this message translates to:
  /// **'What we collect'**
  String get privacyCollectionHeading;

  /// Privacy policy: what data is collected
  ///
  /// In en, this message translates to:
  /// **'When you sign in with Google, Lore receives your name, email address, and profile photo from your Google account through Firebase Authentication. When you use the app, Lore stores what you post: the file metadata you open (the file itself is never uploaded — only its hash and name), the remarks you write, and the artifacts you mark as favorites.'**
  String get privacyCollectionBody;

  /// Privacy policy: heading for the purpose section
  ///
  /// In en, this message translates to:
  /// **'Why we collect it'**
  String get privacyPurposeHeading;

  /// Privacy policy: why the data is collected
  ///
  /// In en, this message translates to:
  /// **'Your account identity is used only to attribute your posts, show you your own favorites, and keep your session signed in. Posted remarks are public — the app\'s whole purpose is a shared conversation around a file. Favorites are different: they are your private shortlist, readable only by you.'**
  String get privacyPurposeBody;

  /// Privacy policy: heading for the storage section
  ///
  /// In en, this message translates to:
  /// **'Where your data is stored'**
  String get privacyStorageHeading;

  /// Privacy policy: where data is stored (Google Cloud / Firebase, project region)
  ///
  /// In en, this message translates to:
  /// **'Authentication data lives in Firebase Authentication and your posts live in Cloud Firestore, both operated by Google in the Google Cloud region selected for this project when its database was created (a choice fixed for the life of the project). Lore does not replicate your data to any other provider.'**
  String get privacyStorageBody;

  /// Privacy policy: heading for the auth provider section
  ///
  /// In en, this message translates to:
  /// **'Signing in with Google'**
  String get privacyAuthProviderHeading;

  /// Privacy policy: what the Google auth provider shares
  ///
  /// In en, this message translates to:
  /// **'Sign-in is handled by Google via Firebase Authentication. When you sign in, Google shares your name, email address, and profile photo with Lore; your Google password is never visible to Lore. Your avatar is your Google profile photo; if it is unavailable, a Gravatar image derived from your email address is shown instead.'**
  String get privacyAuthProviderBody;

  /// Privacy policy: heading for the retention section
  ///
  /// In en, this message translates to:
  /// **'How long we keep it'**
  String get privacyRetentionHeading;

  /// Privacy policy: retention, including the plain disclosure that posted remarks are permanent and survive account deletion
  ///
  /// In en, this message translates to:
  /// **'Your account and its favorites exist until you delete your account (menu → Delete account), which removes your sign-in credentials and all of your favorites. Remarks: once posted, a remark can never be edited. You may delete your own remarks at any time; nobody else can. IMPORTANT: if you delete your account, remarks you posted are NOT deleted with it — they remain publicly visible, attributed to your account\'s user ID, after your account is gone.'**
  String get privacyRetentionBody;

  /// Privacy policy: heading for the ads/analytics section
  ///
  /// In en, this message translates to:
  /// **'No ads, no third-party analytics'**
  String get privacyAdsHeading;

  /// Privacy policy: no ads/analytics yet; Crashlytics mentioned as forthcoming error reporting
  ///
  /// In en, this message translates to:
  /// **'Lore shows no ads and runs no third-party analytics or tracking scripts. The operator may add crash reporting (Firebase Crashlytics) to collect technical error reports — device and stack-trace information, not your posts or browsing — when that service is enabled.'**
  String get privacyAdsBody;

  /// Privacy policy: heading for the security section
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get privacySecurityHeading;

  /// Privacy policy: security posture (Firestore security rules)
  ///
  /// In en, this message translates to:
  /// **'Lore\'s database enforces access rules on every read and write: favorites are readable and deletable only by their owner, remarks can only be posted under your own identity and deleted only by their author, and the app\'s keys are restricted to this site. No system is perfect, so please treat anything you post as public.'**
  String get privacySecurityBody;

  /// Privacy policy: heading for the contact section
  ///
  /// In en, this message translates to:
  /// **'Contact'**
  String get privacyContactHeading;

  /// Privacy policy: contact placeholder the owner must replace with a real email before launch
  ///
  /// In en, this message translates to:
  /// **'Questions about this policy or your data: contact the site operator at [OWNER CONTACT EMAIL — to be added before launch].'**
  String get privacyContactBody;

  /// Drawer item that starts account deletion (destructive action)
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get deleteAccount;

  /// Title of the account-deletion confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get deleteAccountDialogTitle;

  /// Body of the account-deletion confirmation dialog — must state plainly that posted remarks remain permanent after deletion
  ///
  /// In en, this message translates to:
  /// **'This permanently deletes your sign-in and all of your favorites. It cannot be undone.\n\nYour posted remarks are NOT deleted: they remain permanently, attributed to your account\'s user ID, and will stay visible to everyone after your account is gone.'**
  String get deleteAccountDialogBody;

  /// Confirm button in the account-deletion dialog
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get deleteAccountConfirmButton;

  /// Cancel button in the account-deletion dialog
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get deleteAccountCancelButton;

  /// Tooltip for the author-only delete button on a remark row
  ///
  /// In en, this message translates to:
  /// **'Delete your remark'**
  String get deleteRemarkTooltip;

  /// Title of the delete-remark confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Delete your remark?'**
  String get deleteRemarkTitle;

  /// Confirm button in the delete-remark dialog (destructive)
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deleteRemarkConfirmButton;

  /// Cancel button in the delete-remark dialog
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get deleteRemarkCancelButton;

  /// Error shown when deleting a remark fails
  ///
  /// In en, this message translates to:
  /// **'Could not delete your remark. Please try again.'**
  String get remarkDeleteFailed;

  /// Shown when a delete is attempted for a remark the caller did not author
  ///
  /// In en, this message translates to:
  /// **'You can only delete your own remarks.'**
  String get remarkDeleteOnlyOwn;

  /// Confirmation shown after a successful account deletion
  ///
  /// In en, this message translates to:
  /// **'Your account has been deleted.'**
  String get accountDeleted;

  /// Error shown when account deletion fails for a general reason
  ///
  /// In en, this message translates to:
  /// **'Could not delete your account. Please try again.'**
  String get accountDeleteFailed;

  /// Guidance shown when Firebase rejects account deletion with 'requires recent login'
  ///
  /// In en, this message translates to:
  /// **'For security, deleting your account requires a recent sign-in. Please sign out, sign back in, and try again.'**
  String get accountDeleteRequiresRecentLogin;

  /// Heading of the dev-only lock screen shown instead of the app on deployments with a uid allowlist
  ///
  /// In en, this message translates to:
  /// **'Private development environment'**
  String get devLockedTitle;

  /// Lock screen body shown to signed-out / anonymous visitors of a locked deployment
  ///
  /// In en, this message translates to:
  /// **'This deployment is invite-only. Sign in with an allowlisted Google account to continue.'**
  String get devLockedSignInBody;

  /// Lock screen body shown when the signed-in account is not allowlisted on a locked deployment
  ///
  /// In en, this message translates to:
  /// **'The signed-in account is not on this deployment\'s allowlist.'**
  String get devLockedDeniedBody;

  /// Drawer row + screen title for the agent-token management panel (owner decision 2026-12-14)
  ///
  /// In en, this message translates to:
  /// **'Agent tokens'**
  String get agentTokens;

  /// Intro paragraph on the agent-tokens screen explaining what agent tokens are
  ///
  /// In en, this message translates to:
  /// **'Agent tokens let your scripts and AI agents post remarks on artifacts through the Lore API and MCP server, as an identity you name. Each token acts as your agent: remarks it posts are stamped with its name and are permanent.'**
  String get agentTokensIntro;

  /// Empty state of the agent-tokens list
  ///
  /// In en, this message translates to:
  /// **'You have no agent tokens yet. Create one to let a script or agent post remarks as you.'**
  String get agentTokensEmpty;

  /// Heading of the create-agent form
  ///
  /// In en, this message translates to:
  /// **'New agent token'**
  String get agentTokensNew;

  /// Label for the agent display-name field
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get agentTokensNameLabel;

  /// Label for the agent slug field (URL-safe identity, e.g. my-script)
  ///
  /// In en, this message translates to:
  /// **'Slug'**
  String get agentTokensSlugLabel;

  /// Submit button for creating an agent token
  ///
  /// In en, this message translates to:
  /// **'Create token'**
  String get agentTokensCreate;

  /// Warning shown with the freshly created token, which the server never stores in the clear
  ///
  /// In en, this message translates to:
  /// **'Copy this token now — it is shown only once and cannot be recovered. Keep it secret: anyone holding it can post remarks as this agent.'**
  String get agentTokensShownOnce;

  /// Button that copies the freshly created agent token to the clipboard
  ///
  /// In en, this message translates to:
  /// **'Copy token'**
  String get agentTokensCopy;

  /// Confirmation after copying the agent token
  ///
  /// In en, this message translates to:
  /// **'Token copied to the clipboard.'**
  String get agentTokensCopied;

  /// Button that revokes an agent token (stops it working immediately)
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get agentTokensRevoke;

  /// Confirmation dialog title before revoking an agent token
  ///
  /// In en, this message translates to:
  /// **'Revoke this agent token?'**
  String get agentTokensRevokeConfirmTitle;

  /// Confirmation dialog body before revoking an agent token
  ///
  /// In en, this message translates to:
  /// **'The token stops working immediately for your scripts and agents. Remarks it already posted stay as they are. This cannot be undone.'**
  String get agentTokensRevokeConfirmBody;

  /// Badge on an agent row whose token has been revoked
  ///
  /// In en, this message translates to:
  /// **'Revoked'**
  String get agentTokensRevoked;

  /// Helper text under the slug field
  ///
  /// In en, this message translates to:
  /// **'Lowercase letters, numbers and dashes (2-32 characters), e.g. my-script'**
  String get agentTokensSlugHint;

  /// Helper text under the name field (owner report 2026-12-16: Name vs Slug was unclear)
  ///
  /// In en, this message translates to:
  /// **'A human-friendly label for your list, e.g. \"Release Notes Bot\". Scripts never see it.'**
  String get agentTokensNameHint;

  /// Best-practices explainer under the create form (owner report 2026-12-16)
  ///
  /// In en, this message translates to:
  /// **'Naming: the Name is a cosmetic label for your own list — there is no rename, so issue a fresh token instead. The Slug is the agent\'s permanent identity: every remark it posts is stamped agent:<slug>, and the slug is the token\'s address in the API. Pick something stable and descriptive (e.g. \"docs-bot\"). Slugs must be unique — an agent\'s slug, even a revoked one, can never be reused.'**
  String get agentTokensNamingHelp;

  /// Generic cancel button label
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// Generic close button label
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
