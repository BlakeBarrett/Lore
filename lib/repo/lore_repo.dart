import 'package:lore/artifact.dart';
import 'package:lore/remark.dart';

/// Data-access seam for all Lore persistence and auth state.
///
/// Implementations MUST throw on backend failure (no silent error swallowing)
/// so callers can decide how to surface errors. The concrete production
/// implementation lives in [FirebaseLoreRepo] (`lib/repo/firebase_lore_repo.dart`);
/// tests inject a generated mock instead.
abstract class LoreRepo {
  Future<Artifact?> loadArtifact(final String md5sum);

  Future<void> saveArtifact(final Artifact artifact);

  Future<List<Remark>> loadRemarks({required final String md5sum});

  /// Appends a remark. Remarks are permanent to everyone but their author:
  /// the Firestore security rules deny remark updates for everyone and deny
  /// deletes except by the author (`allow delete: if isOwner()`, owner
  /// decision 2026-12-12). The repo exposes create and author-delete only —
  /// no update surface.
  Future<void> saveRemark({
    required final String remark,
    required final String? md5sum,
    required final String? userId,
  });

  /// Deletes one remark by document id. The security rules reject this
  /// unless the caller's uid matches the remark's `userId`, so callers must
  /// treat a [FirebaseException] `permission-denied` as "not your remark".
  Future<void> deleteRemark({required final String remarkId});

  Future<void> addToFavorites({
    required final Artifact? artifact,
    required final String? userId,
  });

  Future<void> removeFromFavorites({
    required final Artifact? artifact,
    required final String? userId,
  });

  Future<List<Artifact>> loadFavoritesArtifacts(
      {required final String? userId});

  /// Bulk-deletes every favorite owned by [userId] — the account-deletion
  /// path (the owner's security rules make favorites owner-deletable,
  /// unlike the immutable remarks). A null [userId] is a no-op. Remarks are
  /// deliberately NOT part of this: they are permanent by design (see
  /// firestore.rules) and the policy discloses that they survive deletion.
  Future<void> deleteUserFavorites({required final String? userId});

  /// Exchanges a JWT recovery token for a session; returns the signed-in
  /// user's e-mail address. Throws if the token is invalid.
  Future<String?> loginWithJwt(final String jwt);

  /// Signs the user in with Google (v1's only interactive auth method).
  /// Interactive implementations open an OAuth popup/redirect; on success the
  /// repo's auth-state stream emits and callers react through it. Throws if
  /// the flow fails or the user cancels.
  Future<void> signInWithGoogle();

  String? get userId;

  String? get userEmail;

  String? get accessToken;
}
