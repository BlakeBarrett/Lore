import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:lore/artifact.dart';
import 'package:lore/lore_controller.dart';
import 'package:lore/md5_utils.dart';
import 'package:lore/repo/lore_repo.dart';
import 'package:lore/remark.dart';

import 'package:flutter_test/flutter_test.dart';

/// Hand-written fake of [LoreRepo]: scripted return values, scripted failures,
/// and call recording. No mocks, no network.
class FakeLoreRepo implements LoreRepo {
  FakeLoreRepo({this.userId = 'user-1'});

  @override
  String? userId;

  // Scripted failures: set a field to an error and the call throws it.
  Object? throwOnLoadArtifact;
  Object? throwOnSaveArtifact;
  Object? throwOnLoadRemarks;
  Object? throwOnSaveRemark;
  Object? throwOnDeleteRemark;
  Object? throwOnAddToFavorites;
  Object? throwOnRemoveFromFavorites;
  Object? throwOnLoadFavorites;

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
  final List<Remark> deletedRemarks = [];
  final List<Artifact> addedToFavorites = [];
  final List<Artifact> removedFavorites = [];
  int loadFavoritesCalls = 0;

  @override
  String? get accessToken => userId == null ? null : 'token';

  @override
  String? get userEmail => userId == null ? null : 'test@example.com';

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
  Future<void> deleteRemark({required final Remark remark}) async {
    if (throwOnDeleteRemark != null) throw throwOnDeleteRemark!;
    deletedRemarks.add(remark);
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
  Future<String?> loginWithJwt(final String jwt) async => userEmail;

  @override
  Future<void> signInWithGoogle() async {}
}

void main() {
  final knownMd5 = md5SumFor('known artifact');
  final knownArtifact = Artifact(path: 'known.txt', md5sum: 'deadbeef');

  group('artifactFromInput', () {
    test('Artifact passes straight through, flagged already-stored', () async {
      final repo = FakeLoreRepo();
      final resolution = await artifactFromInput(knownArtifact, repo);
      expect(resolution.artifact, same(knownArtifact));
      expect(resolution.alreadyStored, isTrue);
      expect(repo.loadedMd5s, isEmpty);
    });

    // TODO: PlatformFile API changed in file_picker ^13.x — needs update.
    /* test('PlatformFile with bytes hashes the bytes', () async {
      final repo = FakeLoreRepo();
      final file = PlatformFile(
          name: 'dropped.png',
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          size: 4);
      final artifact = await artifactFromInput(file, repo);
      expect(artifact.path, 'dropped.png');
      expect(artifact.md5sum, isNotEmpty);
      expect(artifact.sha256, isNotEmpty);
    }); */

    test('String md5 loads from repo; a miss throws ArtifactNotFound',
        () async {
      final repo = FakeLoreRepo()..artifactToReturn = knownArtifact;
      final found = await artifactFromInput(knownMd5, repo);
      expect(found.artifact, same(knownArtifact));
      expect(found.alreadyStored, isTrue);
      expect(repo.loadedMd5s, [knownMd5]);

      // Regression: a miss used to mint `Artifact(path: '', md5sum: hash)`
      // and render that phantom as if it existed.
      final missRepo = FakeLoreRepo();
      await expectLater(
        artifactFromInput(knownMd5, missRepo),
        throwsA(isA<ArtifactNotFoundException>()
            .having((final e) => e.md5sum, 'md5sum', knownMd5)),
      );
    });

    test('String uri becomes an Artifact from its URI', () async {
      final repo = FakeLoreRepo();
      final resolution =
          await artifactFromInput('https://example.com/thing', repo);
      expect(resolution.artifact.path, 'https://example.com/thing');
      expect(
          resolution.artifact.md5sum, md5SumFor('https://example.com/thing'));
      expect(resolution.alreadyStored, isFalse);
    });

    test('plain String is hashed as text', () async {
      final repo = FakeLoreRepo();
      final resolution = await artifactFromInput('hello lore', repo);
      expect(resolution.artifact.path, 'hello lore');
      expect(resolution.artifact.md5sum, md5SumFor('hello lore'));
      expect(resolution.alreadyStored, isFalse);
    });

    test('existing file path hashes the file CONTENTS, not the path string',
        () async {
      // Regression: desktop drag-and-drop forwards paths as Strings; the old
      // String branch md5'd the path text, so the same file on two machines
      // produced two different artifacts.
      final dir = await Directory.systemTemp.createTemp('lore_drop');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/hello.txt')
        ..writeAsStringSync('Hello, world!');

      final resolution = await artifactFromInput(file.path, FakeLoreRepo());

      expect(resolution.artifact.path, file.path);
      expect(resolution.artifact.md5sum, '6cd3556deb0da54bca060b4c39479839');
      expect(resolution.artifact.md5sum, isNot(md5SumFor(file.path)));
      expect(resolution.artifact.sha256, isNotEmpty);
      expect(resolution.alreadyStored, isFalse);
    });

    test('List takes the first Artifact', () async {
      final repo = FakeLoreRepo();
      final other = Artifact(path: 'b.txt', md5sum: 'b');
      final resolution =
          await artifactFromInput(<Artifact>[knownArtifact, other], repo);
      expect(resolution.artifact, same(knownArtifact));
    });
  });

  group('LoreController', () {
    test('select happy path saves artifact, loads remarks, clears error',
        () async {
      final repo = FakeLoreRepo()
        ..remarksToReturn = [const Remark.simple(text: 'nice', id: 'doc-1')];
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.select('hello lore');

      expect(controller.artifact?.path, 'hello lore');
      expect(controller.artifact?.remarks, hasLength(1));
      expect(repo.savedArtifacts, hasLength(1));
      expect(controller.lastError, isNull);
      expect(controller.isCalculating, isFalse);
    });

    test(
        're-opening a stored artifact never re-saves it (no last-opener rename)',
        () async {
      final stored = Artifact(path: 'original-name.png', md5sum: 'deadbeef');
      final repo = FakeLoreRepo()..artifactToReturn = stored;
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      // MD5 search hit: the stored name/path must win untouched, not this
      // opener's local copy.
      await controller.select(knownMd5);
      expect(controller.artifact, same(stored));
      expect(repo.savedArtifacts, isEmpty);

      // Re-select straight from the favorites drawer (bare Artifact).
      await controller.select(stored);
      expect(controller.artifact, same(stored));
      expect(repo.savedArtifacts, isEmpty);
    });

    test('select error sets lastError and leaves state untouched', () async {
      final repo = FakeLoreRepo();
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.select('hello lore');
      final before = controller.artifact;
      final beforeRemarks = controller.artifact?.remarks;

      repo.throwOnSaveArtifact = StateError('boom');
      await controller.select('other thing');

      expect(controller.lastError, contains('boom'));
      expect(controller.errorSerial, 1);
      expect(controller.artifact, same(before));
      expect(controller.artifact?.remarks, equals(beforeRemarks));
      expect(controller.isCalculating, isFalse);
    });

    test('select with an unknown md5 sets the not-found state, no phantom',
        () async {
      final repo = FakeLoreRepo();
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.select(knownMd5);

      // No phantom artifact rendered; the miss is exposed as state.
      expect(controller.artifact, isNull);
      expect(controller.notFoundMd5, knownMd5);
      expect(controller.lastErrorKind, LoreErrorKind.notFound);
      expect(controller.lastError, contains('No artifact with that hash'));
      expect(controller.isCalculating, isFalse);

      // A later successful selection clears the notice.
      await controller.select('hello lore');
      expect(controller.notFoundMd5, isNull);
      expect(controller.lastError, isNull);
    });

    test('select refuses to save an artifact with an empty md5', () async {
      // An '' md5 means hashing failed (or was never done); saving it would
      // create a document every future empty-key lookup collides with.
      final repo = FakeLoreRepo();
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.select(Artifact(path: 'x.txt', md5sum: ''));

      expect(repo.savedArtifacts, isEmpty);
      expect(controller.artifact, isNull);
      expect(controller.lastError, contains('without an md5 key'));
      expect(controller.isCalculating, isFalse);
    });

    test('toggleFavorite adds then removes', () async {
      final repo = FakeLoreRepo();
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.select(knownArtifact);

      await controller.toggleFavorite();
      expect(repo.addedToFavorites, [knownArtifact]);
      expect(controller.favorites, [knownArtifact]);

      await controller.toggleFavorite();
      expect(repo.removedFavorites, [knownArtifact]);
      expect(controller.favorites, isEmpty);
    });

    test('toggleFavorite failure surfaces error, list unchanged', () async {
      final repo = FakeLoreRepo()..throwOnAddToFavorites = StateError('nope');
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.select(knownArtifact);
      await controller.toggleFavorite();

      expect(controller.lastError, contains('nope'));
      expect(controller.favorites, isEmpty);
    });

    test('toggleFavorite: no artifact is silent, a signed-out tap reports',
        () async {
      final repo = FakeLoreRepo();
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.toggleFavorite(); // no artifact selected
      expect(repo.addedToFavorites, isEmpty);
      expect(controller.lastError, isNull);

      // Signed out with an artifact selected: the old code silently returned,
      // so the heart button looked broken. Now it raises an authRequired
      // error the view turns into a SnackBar.
      repo.userId = null;
      await controller.select(knownArtifact);
      var notified = 0;
      controller.addListener(() => notified++);

      await controller.toggleFavorite();

      expect(repo.addedToFavorites, isEmpty);
      expect(controller.lastError, contains('Sign in required'));
      expect(controller.lastErrorKind, LoreErrorKind.authRequired);
      expect(controller.errorSerial, 1);
      expect(notified, greaterThan(0));
    });

    test('addRemark updates remarks only on success', () async {
      final repo = FakeLoreRepo()..remarksToReturn = [];
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.select(knownArtifact);
      final remarksAfterSelect = controller.artifact?.remarks;

      repo.throwOnSaveRemark = StateError('deny');
      await controller.addRemark('failed remark');
      expect(controller.lastError, contains('deny'));
      expect(controller.artifact?.remarks, same(remarksAfterSelect));
      expect(repo.savedRemarks, isEmpty);

      repo.throwOnSaveRemark = null;
      repo.remarksToReturn = [const Remark.simple(text: 'saved', id: 'doc-7')];
      await controller.addRemark('saved');
      expect(controller.lastError, isNull);
      expect(repo.savedRemarks, hasLength(1));
      expect(controller.artifact?.remarks,
          [const Remark.simple(text: 'saved', id: 'doc-7')]);
    });

    test('deleteRemark removes locally only after the repo succeeds', () async {
      const remark = Remark.simple(text: 'delete me', id: 'doc-3');
      final repo = FakeLoreRepo()..remarksToReturn = [remark];
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.select(knownArtifact);
      expect(controller.artifact?.remarks, [remark]);

      repo.throwOnDeleteRemark = StateError('no');
      await controller.deleteRemark(remark);
      expect(controller.lastError, contains('no'));
      expect(controller.artifact?.remarks, [remark]);

      repo.throwOnDeleteRemark = null;
      await controller.deleteRemark(remark);
      expect(controller.artifact?.remarks, isEmpty);
    });

    test(
        'addRemark publishes remarks only while the artifact is still selected (stale-write guard)',
        () async {
      final repo = FakeLoreRepo()..remarksToReturn = [];
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.select(knownArtifact);
      final first = controller.artifact!;

      // Park the next loadRemarks on a gate, then kick off addRemark.
      final completer = Completer<void>();
      repo.loadRemarksGate = completer.future;
      final pendingAdd = controller.addRemark('racing remark');
      await Future<void>.microtask(() {});
      // Let addRemark pass into its gated loadRemarks, then free any
      // LATER loads (the new selection's own load must not park).
      repo.loadRemarksGate = null;
      repo.remarksToReturn = [const Remark.simple(text: 'stale', id: 'doc-9')];

      // The user selects a different artifact while the add is in flight.
      final second = Artifact(path: 'second.txt', md5sum: 'second');
      await controller.select(second);

      completer.complete();
      await pendingAdd;

      // The write itself targeted the original artifact's md5 — correct.
      expect(repo.savedRemarks, hasLength(1));
      // Stale-write guard: the late-arriving remark list must NOT be
      // published onto the first artifact after the selection moved on.
      expect(first.remarks, isEmpty);
      expect(controller.artifact, same(second));
      expect(controller.lastError, isNull);
    });

    test('loadFavorites populates list; anonymous is a no-op', () async {
      final repo = FakeLoreRepo()..favoritesToReturn = [knownArtifact];
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      await controller.loadFavorites();
      expect(controller.favorites, [knownArtifact]);

      repo.userId = null;
      await controller.loadFavorites();
      expect(repo.loadFavoritesCalls, 1); // not called while anonymous
      expect(controller.favorites, [knownArtifact]); // unchanged
    });

    test('drop selects the first artifact', () async {
      final repo = FakeLoreRepo();
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      final second = Artifact(path: 'second.txt', md5sum: 'second');
      await controller.drop([knownArtifact, second]);
      expect(controller.artifact, same(knownArtifact));

      await controller.drop([]); // empty drop is ignored
      expect(controller.artifact, same(knownArtifact));
    });

    test(
        'auth events drive session state and loadFavorites, and dispose cancels the subscription without crashing',
        () async {
      final repo = FakeLoreRepo();
      final auth = StreamController<User?>();
      final controller =
          LoreController(repo: repo, authStateChanges: auth.stream);

      auth.add(FakeFirebaseUser());
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});
      expect(controller.session, isA<FakeFirebaseUser>());
      expect(repo.loadFavoritesCalls, 1);

      // Disposing cancels the subscription: further events are inert and
      // dispose itself must not throw.
      controller.dispose();
      auth.add(null);
      await Future<void>.microtask(() {});
      expect(repo.loadFavoritesCalls, 1);
      await auth.close();
    });

    test(
        'signedOut clears favorites so the next account never sees them, and an in-flight load cannot repopulate them',
        () async {
      final repo = FakeLoreRepo()..favoritesToReturn = [knownArtifact];
      final auth = StreamController<User?>();
      addTearDown(auth.close);
      final controller =
          LoreController(repo: repo, authStateChanges: auth.stream);
      addTearDown(controller.dispose);

      // Sign-in while the favorites load is parked on a gate.
      final gate = Completer<void>();
      repo.loadFavoritesGate = gate.future;
      auth.add(FakeFirebaseUser());
      await Future<void>.microtask(() {});
      expect(repo.loadFavoritesCalls, 1);

      // Sign-out mid-flight: the list clears and the load is invalidated.
      auth.add(null);
      await Future<void>.microtask(() {});
      expect(controller.favorites, isEmpty);

      // The parked load completes with the OLD account's favorites.
      repo.loadFavoritesGate = null;
      gate.complete();
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});
      expect(controller.favorites, isEmpty);
    });

    test(
        'concurrent selects: an older run finishing later must not clobber the newer selection',
        () async {
      final repo = FakeLoreRepo();
      final controller = LoreController(repo: repo);
      addTearDown(controller.dispose);

      // Park the FIRST select inside its loadRemarks. (Two microtask hops:
      // select awaits artifactFromInput, then saveArtifact, then reaches
      // loadRemarks — where it reads the gate.)
      final gate = Completer<void>();
      repo.loadRemarksGate = gate.future;
      final firstPending = controller.select('first');
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});

      // Free subsequent loads, then start a second select that runs to
      // completion while the first is still parked.
      repo.loadRemarksGate = null;
      await controller.select('second');
      expect(controller.artifact?.md5sum, md5SumFor('second'));

      // Now the stale first run finishes: it must NOT publish.
      gate.complete();
      await firstPending;
      expect(controller.artifact?.md5sum, md5SumFor('second'));
      expect(controller.isCalculating, isFalse);
      expect(controller.lastError, isNull);
    });

    test('setCalculating notifies listeners with the busy flag', () async {
      final controller = LoreController(repo: FakeLoreRepo());
      addTearDown(controller.dispose);

      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.setCalculating(true);
      expect(controller.isCalculating, isTrue);
      controller.setCalculating(true); // no-op, no notification
      expect(notifications, 1);
      controller.setCalculating(false);
      expect(notifications, 2);
    });

    test('auth stream error is captured, not rethrown as unhandled', () async {
      // Regression: the gotrue auth stream (ReplaySubject) turns an
      // onError-less listener failure into an unhandled zone exception —
      // i.e. a crash on network errors during offline token refresh.
      final repo = FakeLoreRepo();
      final auth = StreamController<User?>();
      final controller =
          LoreController(repo: repo, authStateChanges: auth.stream);
      addTearDown(controller.dispose);

      // A zone-aware unhandled error would fail the test zone here.
      auth.addError(StateError('token refresh failed offline'));
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});

      expect(controller.lastError, contains('token refresh failed offline'));
      expect(controller.errorSerial, 1);

      // The subscription stays alive and the controller stays usable:
      // further events and normal operations still work.
      auth.add(FakeFirebaseUser());
      await Future<void>.microtask(() {});
      await Future<void>.microtask(() {});
      expect(repo.loadFavoritesCalls, 1);

      await controller.select('hello lore');
      expect(controller.artifact?.path, 'hello lore');
      expect(controller.lastError, isNull); // success clears it
      expect(controller.isCalculating, isFalse);

      await auth.close();
    });

    test('failed select resets isCalculating (drop of junk payload)', () async {
      // Regression for the drop handlers' old bug: raw repo I/O outside
      // select left isCalculating==true (stuck LinearProgressIndicator)
      // whenever a drop failed. Junk now flows through select and fails
      // cleanly.
      final controller = LoreController(repo: FakeLoreRepo());
      addTearDown(controller.dispose);

      await controller.drop([42]); // not an Artifact/String/PlatformFile

      expect(controller.isCalculating, isFalse);
      expect(controller.lastError, contains('Cannot open dropped value'));
      expect(controller.errorSerial, 1);
    });

    test('failed web file drop (rejected bytes future) resets isCalculating',
        () async {
      final controller = LoreController(repo: FakeLoreRepo());
      addTearDown(controller.dispose);

      final failed = Future<({String name, Uint8List bytes})>.error(
          StateError('file gone'));
      await controller.drop([failed]);

      expect(controller.isCalculating, isFalse);
      expect(controller.lastError, contains('file gone'));
    });

    test('web file drop future hashes name+bytes into an artifact', () async {
      final controller = LoreController(repo: FakeLoreRepo());
      addTearDown(controller.dispose);

      final bytes = Uint8List.fromList([1, 2, 3]);
      final dropped = Future<({String name, Uint8List bytes})>.value(
          (name: 'dropped.png', bytes: bytes));
      await controller.drop([dropped]);

      expect(controller.artifact?.path, 'dropped.png');
      expect(controller.artifact?.md5sum, isNotEmpty);
      expect(controller.artifact?.sha256, isNotEmpty);
      expect(controller.isCalculating, isFalse);
      expect(controller.lastError, isNull);
    });
  });
}

/// Minimal fake of [User] for the auth-stream tests. The controller only
/// reads [User.email]; every other [User] member is unreachable through the
/// [LoreController] paths exercised here, so un-stubbed members throw
/// loudly instead of silently defaulting.
class FakeFirebaseUser implements User {
  FakeFirebaseUser({this.email = 'test@test.com'});

  @override
  final String? email;

  @override
  String get uid => 'test-uid';

  @override
  dynamic noSuchMethod(final Invocation invocation) =>
      throw UnimplementedError('FakeFirebaseUser: $invocation not stubbed');
}
