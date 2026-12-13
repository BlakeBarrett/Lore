// Firebase-backed implementation of LoreRepo, using Firestore for persistence
// and firebase_auth for authentication.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../app_config.dart' show AppConfig;
import 'package:lore/artifact.dart';
import 'package:lore/remark.dart';
import 'lore_repo.dart';

/// Firestore-backed repository implementation for Lore.
///
/// Data model mapping:
/// - Artifacts table       → collection `artifacts`, document ID = md5sum
/// - Remarks table         → collection `remarks` with fields: artifactMd5, userId, text, createdAt
/// - Favorites (RPC)       → collection `favorites` with fields: userId, artifactMd5
class FirebaseLoreRepo implements LoreRepo {
  // Firestore instance from AppConfig (overridable via [AppConfig.setMockServices])
  FirebaseFirestore get _firestore => AppConfig.firestore;

  /// Auth instance from AppConfig (overridable via [AppConfig.setMockServices])
  FirebaseAuth get _auth => AppConfig.auth;

  // --- Artifact operations ---

  @override
  Future<Artifact?> loadArtifact(final String md5sum) async {
    try {
      final doc = await _firestore.collection('artifacts').doc(md5sum).get();
      if (!doc.exists) return null;

      final data = doc.data()!;
      // Map Firestore document → Artifact model
      return Artifact(
        path: data['name'] as String, // Stored as 'name' in Firestore
        md5sum: doc.id, // Document ID is the md5sum
        sha256: data['sha256'] as String?,
      );
    } catch (e) {
      rethrow; // Throw on backend failure — don't swallow errors
    }
  }

  @override
  Future<void> saveArtifact(final Artifact artifact) async {
    try {
      final docRef = _firestore.collection('artifacts').doc(artifact.md5sum);
      // Create-if-absent: an artifact's name/path are set by its first
      // creator. An unconditional set() let the last opener rename every
      // artifact it loaded.
      final existing = await docRef.get();
      if (existing.exists) return;
      await docRef.set({
        'name': artifact.path, // Firebase path = document ID + stored name
        'md5': artifact.md5sum, // Denormalized copy of the document ID
        'sha256':
            artifact.sha256, // Nullable SHA-256 (older rows may not have it)
        'path': artifact.path, // Full file path for display
      });
    } catch (e) {
      rethrow;
    }
  }

  // --- Remark operations ---

  @override
  Future<List<Remark>> loadRemarks({required final String md5sum}) async {
    try {
      // Firestore doesn't support JOINs — query remarks where artifactMd5 == md5sum
      final snapshot = await _firestore
          .collection('remarks')
          .where('artifactMd5', isEqualTo: md5sum)
          .orderBy('createdAt', descending: true)
          .get();

      return snapshot.docs.map((final doc) {
        final data = doc.data();
        // Map Firestore document → Remark model (using the positional ctor)
        return Remark(
          data['text'] as String,
          data['userId'] as String?, // Firebase user ID or username
          (data['createdAt'] as Timestamp?)?.toDate(),
          doc.id, // Document ID — the only safe deletion key
        );
      }).toList();
    } catch (e) {
      rethrow;
    }
  }

  @override
  Future<void> saveRemark({
    required final String remark,
    required final String? md5sum,
    required final String? userId,
  }) async {
    try {
      final effectiveUser = userId ?? AppConfig.uid;
      if (effectiveUser == null || effectiveUser.isEmpty) {
        // Anonymous rows were invisible/unclaimable and polluted the
        // remarks collection; callers must gate on auth.
        throw StateError(
            'saveRemark requires a signed-in user (no anonymous remarks).');
      }
      final docRef = _firestore.collection('remarks').doc(); // Auto-generate ID
      await docRef.set({
        'artifactMd5': md5sum ?? '',
        'userId': effectiveUser,
        'text': remark,
        'createdAt': FieldValue.serverTimestamp(), // Firestore server timestamp
      });
    } catch (e) {
      rethrow;
    }
  }

  @override
  Future<void> deleteRemark({required final String remarkId}) async {
    // Rules enforce authorship (`allow delete: if isOwner()`); a caller who
    // is not the author gets permission-denied from Firestore.
    await _firestore.collection('remarks').doc(remarkId).delete();
  }

  // --- Favorite operations (replaces getfavoriteartifactsfor RPC) ---

  @override
  Future<void> addToFavorites({
    required final Artifact? artifact,
    required final String? userId,
  }) async {
    if (artifact == null || userId == null) return;
    try {
      // Doc ID {uid}_{md5}: the write is atomic and idempotent — a double
      // tap (or two devices racing) lands on the same document instead of
      // creating duplicates via check-then-insert.
      await _firestore
          .collection('favorites')
          .doc(_favoriteDocId(userId, artifact.md5sum))
          .set({
        'userId': userId,
        'artifactMd5': artifact.md5sum,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      rethrow;
    }
  }

  @override
  Future<void> removeFromFavorites({
    required final Artifact? artifact,
    required final String? userId,
  }) async {
    if (artifact == null || userId == null) return;
    try {
      await _firestore
          .collection('favorites')
          .doc(_favoriteDocId(userId, artifact.md5sum))
          .delete();
    } catch (e) {
      rethrow;
    }
  }

  static String _favoriteDocId(final String userId, final String md5sum) =>
      '${userId}_$md5sum';

  @override
  Future<List<Artifact>> loadFavoritesArtifacts(
      {required final String? userId}) async {
    try {
      if (userId == null) return [];

      // Step 1: Query favorites for this user
      final favSnap = await _firestore
          .collection('favorites')
          .where('userId', isEqualTo: userId)
          .get();

      // Step 2: Extract artifact md5sums and batch-load each Artifact
      final md5SumList = favSnap.docs
          .map((final doc) => doc['artifactMd5'] as String)
          .toList();

      if (md5SumList.isEmpty) return [];

      // Batch-read artifact documents by their md5sum IDs (Firestore
      // document IDs). There is no 10-doc get() limit — the earlier
      // batching around a fake cap only added a dead loop.
      final docs = await Future.wait(
        md5SumList.map(
            (final md5) => _firestore.collection('artifacts').doc(md5).get()),
      );

      final artifacts = <Artifact>[];
      for (final doc in docs) {
        if (!doc.exists) continue; // Skip deleted artifacts

        final data = doc.data()!;
        artifacts.add(Artifact(
          path: data['name'] as String,
          md5sum: doc.id,
          sha256: data['sha256'] as String?,
        ));
      }

      return artifacts;
    } catch (e) {
      rethrow;
    }
  }

  @override
  Future<void> deleteUserFavorites({required final String? userId}) async {
    if (userId == null || userId.isEmpty) return;
    try {
      final snapshot = await _firestore
          .collection('favorites')
          .where('userId', isEqualTo: userId)
          .get();
      // Firestore caps a WriteBatch at 500 operations; chunk under it.
      const chunkSize = 400;
      final docs = snapshot.docs;
      for (var i = 0; i < docs.length; i += chunkSize) {
        final batch = _firestore.batch();
        for (final doc in docs.skip(i).take(chunkSize)) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    } catch (e) {
      rethrow;
    }
  }

  // --- Authentication operations ---

  @override
  Future<String?> loginWithJwt(final String jwtToken) async {
    try {
      // Firebase Auth does not use JWT recovery tokens.
      // Instead, we accept custom tokens from a trusted backend or use email-link flow.
      //
      // Option A: If jwtToken is a Firebase custom token (signed by Admin SDK):
      final credential = GoogleAuthProvider.credential(
        idToken: jwtToken, // Treat JWT as a Firebase-compatible ID token
      );

      final userCred = await _auth.signInWithCredential(credential);
      return userCred.user?.email;
    } catch (e) {
      rethrow; // Token is invalid — throw to let caller handle the error
    }
  }

  @override
  Future<void> signInWithGoogle() async {
    // signInWithPopup is web-first but the federated mobile implementations
    // back the same call with their native provider flow, so this single
    // path covers web (launch platform) and mobile without branching.
    try {
      await _auth.signInWithPopup(GoogleAuthProvider());
    } catch (e) {
      rethrow; // Popup closed/cancelled or provider error — caller surfaces it
    }
  }

  @override
  String? get userId => AppConfig.uid;

  @override
  String? get userEmail => AppConfig.email;

  @override
  String? get accessToken {
    // Firebase ID tokens are JWTs. Since the abstract interface requires a sync getter,
    // we use the current user's token synchronously. getIdToken(true) forces a refresh
    // and is async, so we fall back to the cached token (valid ~1h) for this getter.
    try {
      final user = _auth.currentUser;
      if (user == null) return null;

      // getIdToken() is async — we can't await in a sync getter, so just check
      // whether we have a user. The caller should use accessTokenAsync when they need the
      // actual token string. See lore_app.dart for the isLoggedIn pattern using currentUser directly.
      return null;
    } catch (e) {
      rethrow;
    }
  }

  /// Async version of accessToken for callers that can await.
  Future<String?> get accessTokenAsync async {
    try {
      final user = _auth.currentUser;
      if (user == null) return null;
      // forceRefresh = false uses cached token (~1h validity)
      return await user.getIdToken(false);
    } catch (e) {
      rethrow;
    }
  }

  // --- Additional convenience methods for Firebase-specific features ---

  /// Subscribe to real-time changes on artifact remarks (Firestore snapshot listener).
  Stream<List<Remark>> remarksStream({required final String md5sum}) {
    return _firestore
        .collection('remarks')
        .where('artifactMd5', isEqualTo: md5sum)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((final snapshot) => snapshot.docs.map((final doc) {
              final data = doc.data();
              // Map Firestore document → Remark model (positional ctor)
              return Remark(
                data['text'] as String,
                data['userId'] as String?, // Firebase user ID or username
                (data['createdAt'] as Timestamp?)?.toDate(),
                doc.id, // Document ID — the only safe deletion key
              );
            }).toList());
  }

  /// Subscribe to real-time changes on all artifacts.
  Stream<List<Artifact>> artifactsStream() {
    return _firestore
        .collection('artifacts')
        .snapshots()
        .map((final snapshot) => snapshot.docs.map((final doc) {
              final data = doc.data();
              return Artifact(
                path: data['name'] as String,
                md5sum: doc.id,
                sha256: data['sha256'] as String?,
              );
            }).toList());
  }

  /// Check if a specific user has favorited a specific artifact.
  Future<bool> isFavorite(final String userId, final String md5sum) async {
    try {
      final doc = await _firestore
          .collection('favorites')
          .doc(_favoriteDocId(userId, md5sum))
          .get();
      return doc.exists;
    } catch (e) {
      rethrow;
    }
  }
}
