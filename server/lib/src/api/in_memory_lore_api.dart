import 'dart:math';

import 'lore_api.dart';
import 'firestore_value_codec.dart' show generateFirestoreId;
import '../models.dart';

/// [LoreApi] over process memory: local dev (`dart run bin/server.dart`
/// with no credentials) and every route test.
///
/// Mirrors the Firestore document shapes the production impl maps, so
/// route behaviour (ids, ordering, ownership fields) matches what the app
/// will see against the real backend.
class InMemoryLoreApi implements LoreApi {
  final Map<String, Artifact> _artifacts = <String, Artifact>{};
  final Map<String, Remark> _remarks = <String, Remark>{};
  final Random _random = Random.secure();

  /// Test/dev seed: register artifacts and remarks directly.
  void seedArtifact(final Artifact artifact) =>
      _artifacts[artifact.md5sum] = artifact;

  Remark seedRemark(final String artifactKey, final Remark remark) {
    final stored = Remark(
      id: remark.id ?? generateFirestoreId(),
      text: remark.text,
      userId: remark.userId,
      timestamp: remark.timestamp ??
          DateTime.now().subtract(Duration(seconds: _random.nextInt(1 << 20))),
    );
    _remarks[stored.id!] = stored;
    _remarkArtifactIds[stored.id!] = artifactKey;
    return stored;
  }

  @override
  Future<Artifact?> loadArtifact(final LoreHash hash) async {
    if (hash.isRecordKey) return _artifacts[hash.value];
    // Alias formats: scan records whose stored digest matches.
    for (final artifact in _artifacts.values) {
      if (_storedDigest(artifact, hash.format) == hash.value) {
        return artifact;
      }
    }
    return null;
  }

  /// The record field an alias [format] resolves against. Adding a hash
  /// format = one case here (plus the field on [Artifact]).
  String? _storedDigest(final Artifact artifact, final HashFormat format) {
    switch (format) {
      case HashFormat.sha256:
        return artifact.sha256?.toLowerCase();
      case HashFormat.md5:
        return null; // record keys never resolve as aliases
    }
  }

  @override
  Future<List<Remark>> loadRemarks(final String artifactKey) async {
    final remarks = _remarks.values
        .where((final r) => _artifactOf(r) == artifactKey)
        .toList()
      ..sort((final a, final b) {
        final at = a.timestamp, bt = b.timestamp;
        if (at == null || bt == null) return 0;
        return bt.compareTo(at); // newest first, like the Firestore query
      });
    return remarks;
  }

  // Remarks carry their artifact via a side map so [Remark] can stay a
  // faithful copy of the app model (which has no artifactMd5 field).
  final Map<String, String> _remarkArtifactIds = <String, String>{};

  String? _artifactOf(final Remark remark) =>
      _remarkArtifactIds[remark.id ?? ''];

  @override
  Future<Remark?> loadRemark(final String id) async => _remarks[id];

  @override
  Future<Remark> createRemark({
    required final String artifactKey,
    required final String userId,
    required final String text,
  }) async {
    final stored = Remark(
      id: generateFirestoreId(),
      text: text,
      userId: userId,
      timestamp: DateTime.now().toUtc(),
    );
    _remarks[stored.id!] = stored;
    _remarkArtifactIds[stored.id!] = artifactKey;
    return stored;
  }

  @override
  Future<void> mintArtifact({
    required final String md5sum,
    final String? name,
  }) async {
    // Create-if-absent, first creator wins — the app's rule.
    _artifacts.putIfAbsent(
      md5sum,
      () => Artifact(md5sum: md5sum, path: name ?? ''),
    );
  }

  @override
  Future<void> deleteRemark(final String id) async {
    if (_remarks.remove(id) == null) {
      throw LoreApiException(404, 'remark $id not found');
    }
    _remarkArtifactIds.remove(id);
  }

  @override
  Future<String?> readinessProblem() async => null;
}
