import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:regexpattern/regexpattern.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'app_config.dart';
import 'artifact.dart';
import 'hash_utils.dart';
import 'remark.dart';
import 'md5_utils.dart';
import 'repo/lore_repo.dart';

/// Outcome of [artifactFromInput]: the resolved [artifact], plus whether it
/// came back from the repo already stored ([alreadyStored]). Callers MUST
/// skip `saveArtifact` for already-stored resolutions — re-saving lets the
/// last opener overwrite the stored `name`/`path` with its own local copy
/// (the "last opener renames the artifact" bug).
class ArtifactResolution {
  const ArtifactResolution(this.artifact, {required this.alreadyStored});

  final Artifact artifact;
  final bool alreadyStored;
}

/// Resolves the loosely-typed `dynamic` that arrives from the UI (search bar,
/// app links, file pickers, drag-and-drop) into an [ArtifactResolution].
///
/// Pure extraction of the old 5-way type cascade in
/// `_LoreScaffoldWidgetState.onArtifactSelected`, so it is unit-testable
/// without any widgets: the only collaborator is [repo], which is consulted
/// solely for the "string that looks like an MD5" branch. Throws whatever the
/// repo/hashing layer throws — callers decide how to surface failures.
Future<ArtifactResolution> artifactFromInput(
    final dynamic value, final LoreRepo repo) async {
  if (value is Artifact) {
    // Every bare Artifact handed to the UI comes from a repo load (favorites
    // drawer, a previously resolved selection): it is already stored.
    return ArtifactResolution(value, alreadyStored: true);
  } else if (value is PlatformFile) {
    // file_picker v12+ removed .bytes/.size — must read from stream.
    // If reading fails or yields empty data we fall back to the on-disk path.
    final bytes = await value.readAsBytes();
    if (bytes.isNotEmpty) {
      final md5sum = await calculateMD5(Stream.fromIterable([bytes]));
      final sha256sum = await sha256FromStream(Stream.fromIterable([bytes]));
      return ArtifactResolution(
          Artifact(path: value.name, md5sum: md5sum, sha256: sha256sum),
          alreadyStored: false);
    }
    // File on disk but no in-memory bytes — let the artifact do its own I/O.
    return ArtifactResolution(await Artifact.fromFile(File(value.path!)),
        alreadyStored: false);
  } else if (value is String) {
    if (value.isMD5()) {
      // A miss throws: the caller shows a "not found" state rather than
      // selecting a phantom artifact built from the search string alone.
      // A hit is repo-loaded state: re-saving it would rename it.
      final stored = await repo.loadArtifact(value);
      if (stored == null) throw ArtifactNotFoundException(value);
      return ArtifactResolution(stored, alreadyStored: true);
    } else if (value.isUri()) {
      return ArtifactResolution(Artifact.fromURI(Uri.parse(value)),
          alreadyStored: false);
    } else if (_existingFile(value) case final File dropped) {
      // Desktop drag-and-drop hands over the dropped path as a plain String.
      // Hash the file's CONTENTS (same as a real file drop), never the path
      // text — two machines dropping the same file must join on one md5.
      return ArtifactResolution(await Artifact.fromFile(dropped),
          alreadyStored: false);
    } else {
      // Not a path on this machine: arbitrary text stays hashed-as-text.
      return ArtifactResolution(Artifact(path: value, md5sum: md5SumFor(value)),
          alreadyStored: false);
    }
  } else if (value is List) {
    return ArtifactResolution(value.first as Artifact, alreadyStored: true);
  } else if (value is Future<({String name, Uint8List bytes})>) {
    // Web dropzone JS `File` handle, already reshaped by the handler into a
    // name+bytes future. Awaiting it *inside* select's try block means a
    // failed file read (or a rejected future handed over by the widget)
    // surfaces as a controller error and resets isCalculating.
    final file = await value;
    final md5sum = await calculateMD5(Stream.fromIterable([file.bytes]));
    final sha256sum = await sha256FromStream(Stream.fromIterable([file.bytes]));
    return ArtifactResolution(
        Artifact(path: file.name, md5sum: md5sum, sha256: sha256sum),
        alreadyStored: false);
  } else {
    // Unrecognisable drop payload: fail loudly instead of minting a
    // meaningless hash artifact from `value.toString()`.
    throw ArgumentError('Cannot open dropped value: $value');
  }
}

/// Returns [value] as a [File] when it names an existing regular file on this
/// machine; null otherwise. Null on web (path strings from the web dropzone
/// are filenames, not readable paths) and for syntactically invalid paths —
/// `File` accepts almost any string, so those simply keep the old
/// hashed-as-text behavior.
File? _existingFile(final String value) {
  if (kIsWeb || value.isEmpty) return null;
  try {
    if (FileSystemEntity.typeSync(value) != FileSystemEntityType.file) {
      return null;
    }
    return File(value);
  } catch (_) {
    return null;
  }
}

/// Thrown by [artifactFromInput] when an explicit MD5 search misses the
/// repo. Rendering `Artifact(path: '', md5sum: hash)` for a miss made the app
/// present a nameless phantom artifact as if it existed; a miss is its own
/// outcome and the controller shows a "not found" state instead.
class ArtifactNotFoundException implements Exception {
  const ArtifactNotFoundException(this.md5sum);

  final String md5sum;

  @override
  String toString() => 'No artifact found for md5 $md5sum';
}

/// What the user should be told, classically, when a controller operation
/// fails. The view maps these to ARB keys (errorLoading / errorSaving /
/// errorAuth); [LoreController.lastError] stays a
/// context+detail English string so unit tests and debug logs keep the
/// actionable specifics without needing a BuildContext.
enum LoreErrorKind {
  load,
  save,
  auth,
  notFound,
  authRequired,

  /// A remark author-delete failed (backend error, or the rules rejected the
  /// delete because the remark belongs to someone else).
  remarkDelete,

  /// A backend operation (account deletion) failed in a way the user can
  /// retry — generic retry guidance, not a sign-in prompt.
  accountDelete,

  /// Firebase rejected a sensitive operation with `requires-recent-login`.
  /// Distinct from [authRequired] (which means "sign in first"): here the
  /// user IS signed in but must sign out and back in before retrying.
  recentLoginRequired,
  unknown,
}

/// View-model for the whole Lore scaffold: owns the selected [artifact],
/// the [favorites] list, the [isCalculating] flag, and the latest repo
/// failure ([lastError]) — state the god-widget used to own.
///
/// Design notes:
/// * `repo` is constructor-injected ([LoreRepo]); the auth event stream is
///   injected as a plain `Stream<AuthState>` seam so unit tests never touch
///   Firebase. The view wires it from `AppConfig.instance.currentUser`
///   .auth.onAuthStateChange, replacing the manual subscription that used to
///   live in `_LoreScaffoldWidgetState.initState`.
/// * Every repo call is wrapped in try/catch. On failure the controller sets
///   [lastError] (a human-readable message; the view shows it verbatim for
///   now — U6 swaps in localized keys) and increments [errorSerial] without
///   mutating any optimistic state. On success the error is cleared.
/// * The view listens via `ListenableBuilder` and disposes this controller.
class LoreController extends ChangeNotifier {
  LoreController({required this.repo, final Stream<User?>? authStateChanges})
      : session = null {
    // The Firebase auth state stream can throw on connection drops; swallow the
    // error with the same semantics as every other failure path here
    // ([lastError] + [errorSerial], no optimistic state touched); the
    // subscription stays alive unless the source itself closes.
    _authSubscription = authStateChanges?.listen(
      _onAuthEvent,
      onError: (final Object e, final StackTrace st) {
        _fail('Auth event stream error.', LoreErrorKind.auth, e);
      },
      cancelOnError: false,
    );
  }

  final LoreRepo repo;

  /// Latest auth session, kept in sync from [authStateChanges]. The view still
  /// reads e-mail/token through [repo] (unchanged behaviour); this is the
  /// reactive hook that replaces the widget-level subscription.
  User? session;

  Artifact? _artifact;
  Artifact? get artifact => _artifact;

  final List<Artifact> _favorites = [];
  List<Artifact> get favorites => List<Artifact>.unmodifiable(_favorites);

  bool _isCalculating = false;
  bool get isCalculating => _isCalculating;

  String? _lastError;
  String? get lastError => _lastError;

  LoreErrorKind _lastErrorKind = LoreErrorKind.unknown;
  LoreErrorKind get lastErrorKind => _lastErrorKind;

  /// Monotonically increasing counter, bumped on every failure even when the
  /// message repeats, so the view can show one SnackBar per error.
  int _errorSerial = 0;
  int get errorSerial => _errorSerial;

  /// MD5 of the most recent explicit hash search that missed the repo, or
  /// null. While this is set the view renders the FIRST-REMARK invitation
  /// (owner brief 2026-12-16: an unknown hash is an opening — "be the
  /// first to remark" — not a dead-end notice). Cleared when the first
  /// remark mints the record or any later selection succeeds.
  String? _notFoundMd5;
  String? get notFoundMd5 => _notFoundMd5;

  /// Filename hint for the first-remark flow: the landing page's drop
  /// navigates to `/<md5>?name=<file>` for a not-yet-seen hash, and the
  /// scaffold hands that name over here so the first remark mints the
  /// artifact record with a real name instead of an empty one. Consumed
  /// (cleared) when the record is created or a selection succeeds.
  String? _nameHint;
  set nameHint(final String? value) => _nameHint = value;

  /// Generation token for [select]: concurrent selections (rapid search
  /// submissions, a drop racing a picker) can complete out of order, and an
  /// older completion must not clobber a newer artifact. Each run captures
  /// the current value and only publishes while it still matches.
  int _selectGeneration = 0;

  /// Identity the in-flight [_loadFavorites] belongs to. Results are
  /// published only while it still matches [repo.userId], so a load for a
  /// previous account can never repopulate favorites after sign-out or a
  /// user switch.
  String? _favoritesOwner;

  StreamSubscription<User?>? _authSubscription;
  bool _disposed = false;

  void _onAuthEvent(final User? user) {
    debugPrint('Firebase auth state change: ${user?.email ?? "signed out"}');
    session = user;
    if (user == null) {
      // Signed out: drop the previous account's state so the drawer can't render
      // another user's favorites, and invalidate any in-flight load.
      _favorites.clear();
      _favoritesOwner = null;
    } else {
      // Signed in (or session restored): fire-and-forget, like the old widget listener.
      // loadFavorites captures its own failures into [lastError].
      loadFavorites();
    }
    _notify();
  }

  /// Selects an artifact from any of the loose UI input shapes
  /// (see [artifactFromInput]): resolves it, saves it when it is genuinely
  /// new (already-stored artifacts are never re-saved, so a later opener
  /// cannot rename them), loads its remarks, and publishes it. On any
  /// failure [lastError] is set and the previously selected artifact stays
  /// untouched.
  Future<void> select(final dynamic value) async {
    final generation = ++_selectGeneration;
    setCalculating(true);
    try {
      final resolution = await artifactFromInput(value, repo);
      final artifact = resolution.artifact;
      // An empty md5 is a failed hash, not a key: saving it would mint a
      // document every future '' lookup collides with (WP-APP).
      if (artifact.md5sum.isEmpty) {
        throw StateError('Refusing to save an artifact without an md5 key.');
      }
      // Only genuinely-new artifacts get saved: re-saving a repo-loaded one
      // lets this opener overwrite the stored name/path with its local copy.
      if (!resolution.alreadyStored) {
        await repo.saveArtifact(artifact);
      }
      artifact.remarks = await repo.loadRemarks(md5sum: artifact.md5sum);
      // Stale-run guard: a newer select (or sign-out) superseded this one
      // while the awaits ran — publishing now would show the wrong artifact.
      if (generation != _selectGeneration) return;
      _artifact = artifact;
      _notFoundMd5 = null;
      _nameHint = null;
      _lastError = null;
    } on ArtifactNotFoundException catch (e) {
      // Explicit hash miss: a real outcome, not a load failure. The miss
      // IS the first-remark invitation now (owner brief 2026-12-16) —
      // whatever was on screen steps aside so the invitation owns the
      // body; the name hint (if any) stays for the first remark.
      if (generation == _selectGeneration) {
        _artifact = null;
        _notFoundMd5 = e.md5sum;
        _fail(
            'No artifact with that hash was found.', LoreErrorKind.notFound, e);
      }
    } catch (e) {
      if (generation == _selectGeneration) {
        // A rules rejection is a sign-in problem, not a load failure: telling
        // the user "Could not load" hides the one action that fixes it
        // (guest artifact creation is denied when anonymous auth is off).
        final kind = (e is FirebaseException && e.code == 'permission-denied')
            ? LoreErrorKind.authRequired
            : LoreErrorKind.load;
        _fail('Could not open that artifact.', kind, e);
      }
    } finally {
      // Only the newest run owns the busy flag; older completions must not
      // clear it while a newer selection is still loading.
      if (generation == _selectGeneration) {
        setCalculating(false);
      }
    }
  }

  Future<void> search(final String value) => select(value);

  /// Opens the platform file picker and selects the chosen file.
  Future<void> openFile() async {
    try {
      final file = await FilePicker.pickFile();
      if (file != null) {
        await select(file);
      }
    } catch (e) {
      _fail('Could not open the file picker.', LoreErrorKind.load, e);
    }
  }

  /// Adds/removes the current artifact from favorites. The backend call
  /// happens first; the local list only changes after it succeeds (so a
  /// failure needs no optimistic rollback — the heart never flips on its
  /// own; see `LoreAppBar._buildFavoriteToggle`).
  Future<void> toggleFavorite() async {
    final artifact = _artifact;
    if (artifact == null) return;
    final userId = repo.userId;
    if (userId == null) {
      // Signed out: a silent return made the heart look broken (WP-APP).
      // Report it so the view's authRequired SnackBar tells the user why.
      _fail('Sign in required to update favorites.', LoreErrorKind.authRequired,
          'signed out');
      return;
    }

    try {
      if (_favorites.contains(artifact)) {
        await repo.removeFromFavorites(artifact: artifact, userId: userId);
        _favorites.remove(artifact);
      } else {
        await repo.addToFavorites(artifact: artifact, userId: userId);
        _favorites.add(artifact);
      }
      _lastError = null;
    } catch (e) {
      _fail('Could not update favorites.', LoreErrorKind.save, e);
    }
    _notify();
  }

  /// Saves [text] as a remark on the current artifact, then reloads the
  /// artifact's remarks. Remarks change only on success. Returns whether the
  /// write succeeded — the remark entry field uses it to decide whether to
  /// clear the user's draft (a failed save must not eat their text).
  ///
  /// When the screen is showing the first-remark invitation ([notFoundMd5]
  /// is set), this is the MINTING write: the artifact record is created
  /// (create-if-absent, so a racing first remark is a harmless no-op) and
  /// the remark becomes its opening entry. Owner brief 2026-12-16: an
  /// unknown hash leads to "be the first to remark", never a dead end.
  Future<bool> addRemark(final String text) async {
    final freshMd5 = _notFoundMd5;
    if (freshMd5 != null) {
      final name = _nameHint ?? '';
      try {
        await repo.saveArtifact(Artifact(path: name, md5sum: freshMd5));
        await repo.saveRemark(
          remark: text,
          md5sum: freshMd5,
          userId: repo.userId,
        );
        final remarks = await repo.loadRemarks(md5sum: freshMd5);
        _artifact = Artifact(path: name, md5sum: freshMd5, remarks: remarks);
        _notFoundMd5 = null;
        _nameHint = null;
        _lastError = null;
        _notify();
        return true;
      } catch (e) {
        // A rules rejection here is a sign-in problem, not a save failure
        // (same mapping as select's catch): artifact creation requires
        // sign-in, and guests hold anonymous sessions.
        final kind = (e is FirebaseException && e.code == 'permission-denied')
            ? LoreErrorKind.authRequired
            : LoreErrorKind.save;
        _fail('Could not save your remark.', kind, e);
        return false;
      }
    }
    final artifact = _artifact;
    if (artifact == null) return false;
    // Capture the join key up front: every call below targets THIS artifact,
    // even if the selection changes mid-flight.
    final md5sum = artifact.md5sum;

    try {
      await repo.saveRemark(
        remark: text,
        md5sum: md5sum,
        userId: repo.userId,
      );
      final remarks = await repo.loadRemarks(md5sum: md5sum);
      // Stale-write guard: if the user selected a different artifact while
      // the awaits ran, don't publish remarks onto a selection that already
      // moved on (the server-side write against [md5sum] is still correct).
      if (identical(_artifact, artifact)) {
        artifact.remarks = remarks;
      }
      _lastError = null;
      _notify();
      return true;
    } catch (e) {
      _fail('Could not save your remark.', LoreErrorKind.save, e);
      return false;
    }
  }

  /// Deletes one of the current user's own remarks (owner policy
  /// 2026-12-12: remarks are permanent to everyone except the author, who
  /// may remove their own). The Firestore rules enforce authorship
  /// server-side; the local check only avoids a doomed round-trip and keeps
  /// the UI honest. Returns true when the remark is gone (including the
  /// already-deleted case), false with a surfaced failure otherwise.
  Future<bool> deleteRemark(final Remark remark) async {
    final artifact = _artifact;
    final id = remark.id;
    if (artifact == null || id == null || id.isEmpty) return false;
    final uid = repo.userId;
    if (uid == null || remark.author != uid) {
      _fail('You can only delete your own remarks.', LoreErrorKind.remarkDelete,
          StateError('not signed in, or remark belongs to another user'));
      return false;
    }
    final md5sum = artifact.md5sum;
    try {
      await repo.deleteRemark(remarkId: id);
      final remarks = await repo.loadRemarks(md5sum: md5sum);
      // Stale-selection guard, same contract as addRemark: the server-side
      // delete is keyed to this artifact and stands regardless; only the
      // published view is conditional.
      if (identical(_artifact, artifact)) {
        artifact.remarks = remarks;
      }
      _lastError = null;
      _notify();
      return true;
    } catch (e) {
      _fail('Could not delete your remark.', LoreErrorKind.remarkDelete, e);
      return false;
    }
  }

  Future<void> loadFavorites() async {
    final owner = repo.userId;
    if (owner == null) return;
    _favoritesOwner = owner;
    try {
      final favorites = await repo.loadFavoritesArtifacts(userId: owner);
      // Stale-run guard: sign-out (or switching accounts) during the await
      // means these favorites belong to nobody (or somebody else) now.
      if (_favoritesOwner != owner) return;
      _favorites
        ..clear()
        ..addAll(favorites);
      _lastError = null;
    } catch (e) {
      if (_favoritesOwner == owner) {
        _fail('Could not load favorites.', LoreErrorKind.load, e);
      }
    }
    _notify();
  }

  /// Deletes the signed-in user's account: first every favorite they own
  /// (owner-deletable per the security rules), then the Firebase Auth user
  /// itself. Remarks are NOT deleted — the owner's rules make them immutable
  /// and non-deletable, and the privacy policy + confirmation dialog both
  /// disclose that they outlive the account.
  ///
  /// Favorites go first because once the auth user is gone the client can
  /// no longer authenticate its own favorites. Firebase may reject
  /// [User.delete] with `requires-recent-login` for a stale session: that
  /// surfaces as [LoreErrorKind.recentLoginRequired] so the view can give
  /// the specific "sign out, sign back in, retry" guidance (a full
  /// re-auth flow is deliberately NOT built for v1 — the favorites work is
  /// already done and idempotent, so a retry is safe).
  ///
  /// Returns true only on full success; failures follow the existing
  /// [lastError]/[errorSerial] pattern and touch no other state.
  Future<bool> deleteAccount() async {
    final userId = repo.userId;
    if (userId == null) {
      _fail('Sign in required to delete your account.',
          LoreErrorKind.authRequired, 'signed out');
      return false;
    }
    try {
      await repo.deleteUserFavorites(userId: userId);
      // Our own copy is gone with the account; do the same locally so the
      // drawer can't show them while the auth stream settles.
      _favorites.clear();
      _favoritesOwner = null;
      await AppConfig.deleteUser();
      _lastError = null;
      _notify();
      return true;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        _fail('Account deletion requires a recent sign-in.',
            LoreErrorKind.recentLoginRequired, e);
      } else {
        _fail('Could not delete your account.', LoreErrorKind.accountDelete, e);
      }
      return false;
    } catch (e) {
      _fail('Could not delete your account.', LoreErrorKind.accountDelete, e);
      return false;
    }
  }

  /// Drop-target entry point. The handlers forward their raw dropped
  /// objects (desktop `desktop_drop` items, web dropzone values, or plain
  /// artifacts/strings); the first one wins and every shape is resolved by
  /// [select], whose try/finally guarantees `isCalculating` resets even when
  /// hashing, the repo, or the file itself blows up.
  Future<void> drop(final List<dynamic> values) async {
    if (values.isNotEmpty) {
      await select(values.first);
    }
  }

  /// Exposed so the drop handlers can drive the busy indicator while they
  /// hash a dropped file before [drop] runs.
  void setCalculating(final bool value) {
    if (_isCalculating != value) {
      _isCalculating = value;
      _notify();
    }
  }

  void _fail(
    final String context,
    final LoreErrorKind kind,
    final Object error,
  ) {
    _lastErrorKind = kind;
    _lastError = '$context $error';
    _errorSerial++;
    debugPrint(_lastError);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _authSubscription?.cancel();
    _authSubscription = null;
    super.dispose();
  }
}
