import '../models.dart';

/// Data-access seam behind the /v1 HTTP routes.
///
/// Implementations: [InMemoryLoreApi] (dev/tests, no credentials) and
/// `FirestoreLoreApi` (Firestore REST with service-account credentials).
/// Implementations MUST throw on backend failure (never swallow) so the HTTP
/// layer can map failures to 5xx; "not found" is signalled by returning
/// null, not by throwing.
abstract class LoreApi {
  /// The artifact for [hash], or null when Lore has nothing under it.
  ///
  /// Record-key hashes (see [LoreHash.isRecordKey]) look the document up
  /// directly; alias formats resolve through the record's stored digest
  /// field. Implementations own that dispatch — callers branch on the
  /// miss MEANING via [LoreHash.isRecordKey]: a record-key miss is
  /// "unknown to Lore" (permanence invariant: a real miss is an alarm),
  /// an alias miss only means "not resolvable this way".
  Future<Artifact?> loadArtifact(final LoreHash hash);

  /// Remarks for the artifact record key [artifactKey] (a
  /// [LoreHash] with [LoreHash.isRecordKey], already resolved), newest
  /// first.
  Future<List<Remark>> loadRemarks(final String artifactKey);

  /// The remark with Firestore id [id], or null when it does not exist.
  /// Used to enforce `userId == token.sub` before a delete.
  Future<Remark?> loadRemark(final String id);

  /// Creates a remark under the artifact record key [artifactKey]
  /// (resolved from the caller's [LoreHash]) authored by [userId] (the
  /// caller — the HTTP layer — guarantees [userId] came from a verified
  /// credential, never from the request body). Returns the stored remark
  /// including its id.
  Future<Remark> createRemark({
    required final String artifactKey,
    required final String userId,
    required final String text,
  });

  /// Mint the artifact record [md5sum] if (and only if) it does not exist
  /// yet. Server write paths (REST + MCP remarks) call this before
  /// [createRemark]: the app mints on the client side when a human opens
  /// an unknown hash, but an agent writing through the API must not leave
  /// remarks that `lore_get_artifact` cannot resolve. Create-if-absent
  /// semantics mirror the app: the FIRST creator's name wins, and a
  /// concurrent or later mint is a no-op — never an error, never a rename.
  Future<void> mintArtifact({
    required final String md5sum,
    final String? name,
  });

  /// Deletes the remark with id [id]. Ownership checks happen in the HTTP
  /// layer via [loadRemark]; implementations should also 404-map a missing
  /// document to a [LoreApiException] with `statusCode = 404`.
  Future<void> deleteRemark(final String id);

  /// Readiness probe for GET /ready. Null means ready; a non-null string is
  /// a human-readable problem to surface. MUST NOT do network I/O on the
  /// request path for the v1 scaffold (Firestore readiness = live smoke
  /// test until the backend is provisioned).
  Future<String?> readinessProblem();
}

/// A backend failure carrying an HTTP-ish status code (0 = transport
/// failure). The HTTP layer maps 404 → not_found, everything else → 502.
class LoreApiException implements Exception {
  LoreApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'LoreApiException($statusCode): $message';
}
