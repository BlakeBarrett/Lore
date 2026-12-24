import 'package:firebase_auth/firebase_auth.dart';
import 'package:lore/artifact.dart';
import 'package:lore/repo/lore_repo.dart';
import 'package:lore/remark.dart';
import 'package:mockito/mockito.dart';

/// Shared no-arg call recorder for widget tests. Lives in a helper (not in
/// another test file) so importing it from a test never pulls in a second
/// `main()` — no test file imports another test file.
class MockFunction extends Mock {
  void call();
}

/// Hand-written fake of [FirebaseAuth] for widget tests: reports the scripted
/// [currentUser] and nothing else. Injected via `AppConfig.setMockServices`
/// so the static accessors never touch the (un-initialised) FirebaseAuth
/// singleton. Un-stubbed members throw loudly rather than silently default —
/// the scaffold build path only reads [currentUser].
class FakeFirebaseAuth implements FirebaseAuth {
  FakeFirebaseAuth({this.currentUser});

  @override
  final User? currentUser;

  @override
  Stream<User?> authStateChanges() => const Stream<User?>.empty();

  @override
  dynamic noSuchMethod(final Invocation invocation) =>
      throw UnimplementedError('FakeFirebaseAuth: $invocation not stubbed');
}

/// Hand-written fake of [User] for the account-deletion tests: records
/// [delete] calls, can script a delete failure (e.g. the
/// `requires-recent-login` FirebaseAuthException), and can append to a shared
/// [callLog] so tests can assert favorites-then-auth ordering. Everything
/// else throws — un-stubbed members must not silently default.
class FakeUser implements User {
  FakeUser({this.deleteError, this.callLog, this.anonymous = false});

  /// When set, [delete] throws it instead of succeeding.
  final Object? deleteError;

  /// Optional shared log: entries appended in call order, across fakes.
  final List<String>? callLog;

  /// Whether this stands in for an anonymous guest session rather than a
  /// real signed-in account (drives AppConfig.isRealUser / the drawer).
  final bool anonymous;

  int deleteCalls = 0;

  @override
  String get uid => 'user-1';

  @override
  String? get email => 'test@example.com';

  /// The scaffold build reads photoURL for the drawer avatar (Google photo
  /// first, Gravatar fallback). These tests don't assert avatars — null
  /// keeps them on the email/icon path.
  @override
  String? get photoURL => null;

  /// FakeUser stands in for a signed-in account (the drawer's account
  /// actions and AppConfig.isRealUser key off this). noSuchMethod throws on
  /// unstubbed members, so isAnonymous must be explicit; [anonymous] lets a
  /// test pose as a guest session.
  @override
  bool get isAnonymous => anonymous;

  @override
  Future<void> delete() async {
    if (deleteError != null) throw deleteError!;
    deleteCalls++;
    callLog?.add('auth.delete');
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) =>
      throw UnimplementedError('FakeUser: $invocation not stubbed');
}

/// Hand-written fake of [LoreRepo]: scripted return values, scripted failures,
/// and call recording. No mocks, no network. Shared by the controller tests
/// and the root-view (LoreScaffoldWidget) tests.
class FakeLoreRepo implements LoreRepo {
  FakeLoreRepo(
      {this.userId = 'user-1', this.email = 'test@example.com', this.callLog});

  @override
  String? userId;

  /// Display e-mail the drawer header renders (also drives the Gravatar
  /// fetch). Empty/null keeps the header on the placeholder icon — widget
  /// tests that sign the repo in but don't mock image networking set this
  /// to ''.
  final String? email;

  // Scripted failures: set a field to an error and the call throws it.
  Object? throwOnLoadArtifact;
  Object? throwOnSaveArtifact;
  Object? throwOnLoadRemarks;
  Object? throwOnSaveRemark;
  Object? throwOnAddToFavorites;
  Object? throwOnRemoveFromFavorites;
  Object? throwOnLoadFavorites;
  Object? throwOnDeleteUserFavorites;

  Artifact? artifactToReturn;
  List<Remark> remarksToReturn = [];
  List<Artifact> favoritesToReturn = [];

  /// When set, [loadRemarks] awaits this future before returning — lets a
  /// test hold the load open across a concurrent select (stale-write race).
  Future<void>? loadRemarksGate;

  /// When set, [loadFavoritesArtifacts] awaits this future before returning
  /// — lets a test hold the load open across a sign-out (stale-favorites
  /// race).
  Future<void>? loadFavoritesGate;

  final List<String> loadedMd5s = [];
  final List<Artifact> savedArtifacts = [];
  final List<Remark> savedRemarks = [];
  final List<String> deletedRemarkIds = [];

  /// When set, [deleteRemark] throws this instead of recording the delete.
  Object? throwOnDeleteRemark;
  final List<Artifact> addedToFavorites = [];
  final List<Artifact> removedFavorites = [];
  int loadFavoritesCalls = 0;
  int deleteUserFavoritesCalls = 0;

  /// Optional shared log (paired with [FakeUser.callLog]): entries appended
  /// in call order, so ordering across fakes is assertable.
  final List<String>? callLog;

  @override
  String? get accessToken => userId == null ? null : 'token';

  @override
  String? get userEmail =>
      (userId == null || email == null || email!.isEmpty) ? null : email;

  @override
  Future<Artifact?> loadArtifact(final String md5sum) async {
    if (throwOnLoadArtifact != null) throw throwOnLoadArtifact!;
    loadedMd5s.add(md5sum);
    return artifactToReturn;
  }

  @override
  Future<void> saveArtifact(final Artifact artifact) async {
    if (throwOnSaveArtifact != null) throw throwOnSaveArtifact!;
    savedArtifacts.add(artifact);
  }

  @override
  Future<List<Remark>> loadRemarks({required final String md5sum}) async {
    if (throwOnLoadRemarks != null) throw throwOnLoadRemarks!;
    if (loadRemarksGate != null) await loadRemarksGate;
    return remarksToReturn;
  }

  @override
  Future<void> saveRemark({
    required final String remark,
    required final String? md5sum,
    required final String? userId,
  }) async {
    if (throwOnSaveRemark != null) throw throwOnSaveRemark!;
    savedRemarks.add(Remark.simple(text: remark, author: userId));
  }

  @override
  Future<void> deleteRemark({required final String remarkId}) async {
    if (throwOnDeleteRemark != null) throw throwOnDeleteRemark!;
    deletedRemarkIds.add(remarkId);
  }

  @override
  Future<void> addToFavorites({
    required final Artifact? artifact,
    required final String? userId,
  }) async {
    if (throwOnAddToFavorites != null) throw throwOnAddToFavorites!;
    if (artifact != null) addedToFavorites.add(artifact);
  }

  @override
  Future<void> removeFromFavorites({
    required final Artifact? artifact,
    required final String? userId,
  }) async {
    if (throwOnRemoveFromFavorites != null) {
      throw throwOnRemoveFromFavorites!;
    }
    if (artifact != null) removedFavorites.add(artifact);
  }

  @override
  Future<List<Artifact>> loadFavoritesArtifacts(
      {required final String? userId}) async {
    if (throwOnLoadFavorites != null) throw throwOnLoadFavorites!;
    loadFavoritesCalls++;
    if (loadFavoritesGate != null) await loadFavoritesGate;
    return favoritesToReturn;
  }

  @override
  Future<void> deleteUserFavorites({required final String? userId}) async {
    if (throwOnDeleteUserFavorites != null) {
      throw throwOnDeleteUserFavorites!;
    }
    deleteUserFavoritesCalls++;
    callLog?.add('repo.deleteUserFavorites');
  }

  @override
  Future<String?> loginWithJwt(final String jwt) async => userEmail;

  /// Scripted failure for [signInWithGoogle]; call count recorded too.
  Object? throwOnSignInWithGoogle;
  int signInWithGoogleCalls = 0;

  @override
  Future<void> signInWithGoogle() async {
    if (throwOnSignInWithGoogle != null) throw throwOnSignInWithGoogle!;
    signInWithGoogleCalls++;
  }
}
